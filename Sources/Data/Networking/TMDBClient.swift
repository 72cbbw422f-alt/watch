import Foundation
import CryptoKit

enum TMDBError: LocalizedError {
    case missingAccessToken
    case invalidResponse
    case httpStatus(Int)
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .missingAccessToken:
            "TMDB access token is missing. Add TMDBAccessToken to the app configuration."
        case .invalidResponse:
            "The server returned an invalid response."
        case .httpStatus(let status):
            "TMDB returned HTTP status \(status)."
        case .decodingFailed:
            "The response from TMDB could not be decoded."
        }
    }
}


/// Shares the weekly trending response between Home and Discover. These screens
/// can appear close together; coalescing the request avoids duplicate TMDB calls
/// and keeps a warm result available when the user changes tabs.
actor TMDBTrendingCache {
    static let shared = TMDBTrendingCache()

    private struct CachedValue: Codable {
        let items: [MediaItem]
        let expiresAt: Date
        let storedAt: Date
    }

    // Keep cache entries and in-flight work isolated by credential fingerprint.
    // Only the one-way fingerprint is used in the key; the bearer token is never stored.
    private let defaults: UserDefaults
    private var values: [String: CachedValue] = [:]
    private var inFlight: [String: Task<[MediaItem], Error>] = [:]
    private let freshLifetime: TimeInterval = 15 * 60
    private let staleLifetime: TimeInterval = 24 * 60 * 60

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load(using client: TMDBClient, forceRefresh: Bool = false) async throws -> [MediaItem] {
        let key = await client.accessTokenFingerprint()
        let now = Date.now
        values = values.filter { $0.value.storedAt.addingTimeInterval(staleLifetime) > now }

        if !forceRefresh, let cached = values[key], cached.expiresAt > now {
            return cached.items
        }

        if !forceRefresh, let cached = diskValue(for: key), cached.storedAt.addingTimeInterval(staleLifetime) > now {
            values[key] = cached
            // A stale-but-recent shelf is better than a blank hero while TMDB
            // responds. Refresh it in the background and replace it on success.
            if cached.expiresAt <= now {
                refreshInBackground(using: client, key: key)
            }
            return cached.items
        }

        // Coalesce only requests made with the same credential fingerprint.
        if let request = inFlight[key] {
            return try await request.value
        }

        let request = Task { try await client.trendingThisWeek() }
        inFlight[key] = request

        do {
            let items = try await request.value
            store(items, for: key)
            inFlight[key] = nil
            return items
        } catch {
            inFlight[key] = nil
            throw error
        }
    }

    private func diskValue(for key: String) -> CachedValue? {
        guard let data = defaults.data(forKey: storageKey(for: key)) else { return nil }
        return try? JSONDecoder().decode(CachedValue.self, from: data)
    }

    private func store(_ items: [MediaItem], for key: String) {
        let now = Date.now
        let cached = CachedValue(items: items, expiresAt: now.addingTimeInterval(freshLifetime), storedAt: now)
        values[key] = cached
        if let data = try? JSONEncoder().encode(cached) {
            defaults.set(data, forKey: storageKey(for: key))
        }
    }

    private func storageKey(for key: String) -> String {
        "watchlist.tmdb.trending.v1.\(key)"
    }

    private func refreshInBackground(using client: TMDBClient, key: String) {
        guard inFlight[key] == nil else { return }
        let request = Task { try await client.trendingThisWeek() }
        inFlight[key] = request
        Task {
            do {
                let items = try await request.value
                store(items, for: key)
                inFlight[key] = nil
            } catch {
                inFlight[key] = nil
            }
        }
    }
}

/// Coalesces identical TV-series detail requests across independently-created
/// TMDBClient instances. The access token is part of the private cache key so
/// changing credentials cannot reuse a response fetched with an older token.
actor TMDBSeriesDetailsCache {
    static let shared = TMDBSeriesDetailsCache()

    private struct Key: Hashable {
        let seriesID: Int
        let accessTokenFingerprint: String
    }

    private struct CachedValue {
        let details: TVSeriesDetails
        let expiresAt: Date
    }

    private var values: [Key: CachedValue] = [:]
    private var inFlight: [Key: Task<TVSeriesDetails, Error>] = [:]
    private let lifetime: TimeInterval = 5 * 60

    func load(seriesID: Int, accessToken: String, using client: TMDBClient) async throws -> TVSeriesDetails {
        // Retain only a one-way fingerprint, never the bearer token itself.
        let tokenFingerprint = SHA256.hash(data: Data(accessToken.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        let key = Key(seriesID: seriesID, accessTokenFingerprint: tokenFingerprint)
        let now = Date.now

        values = values.filter { $0.value.expiresAt > now }
        if let cached = values[key] {
            WatchlistPerformanceLog.mark("tmdb.tv_details.cache_hit id=\(seriesID)")
            return cached.details
        }

        if let request = inFlight[key] {
            WatchlistPerformanceLog.mark("tmdb.tv_details.request_joined id=\(seriesID)")
            return try await request.value
        }

        let request = Task {
            try await client.fetchTelevisionDetailsUncached(id: seriesID)
        }
        inFlight[key] = request

        do {
            let details = try await request.value
            values[key] = CachedValue(details: details, expiresAt: .now.addingTimeInterval(lifetime))
            inFlight[key] = nil
            WatchlistPerformanceLog.mark("tmdb.tv_details.cache_store id=\(seriesID)")
            return details
        } catch {
            inFlight[key] = nil
            throw error
        }
    }
}

/// Shares streaming-availability lookups across clients and notification sync passes.
/// Cache identity includes title type, title ID, region and a one-way token fingerprint.
actor TMDBWatchProviderCache {
    static let shared = TMDBWatchProviderCache()
    private struct Key: Hashable { let mediaPath: String; let mediaID: Int; let country: String; let accessTokenFingerprint: String }
    private struct CachedValue { let result: TMDBWatchProviderResult; let expiresAt: Date }
    private var values: [Key: CachedValue] = [:]
    private var inFlight: [Key: Task<TMDBWatchProviderResult?, Error>] = [:]
    private let lifetime: TimeInterval = 15 * 60
    func load(for item: MediaItem, country: String, using client: TMDBClient) async throws -> TMDBWatchProviderResult? {
        let fingerprint = await client.accessTokenFingerprint()
        let key = Key(mediaPath: item.kind.tmdbPath, mediaID: item.id, country: country, accessTokenFingerprint: fingerprint)
        values = values.filter { $0.value.expiresAt > .now }
        if let cached = values[key] {
            WatchlistPerformanceLog.mark("tmdb.watch_providers.cache_hit id=\(item.id) region=\(country)")
            return cached.result
        }
        if let request = inFlight[key] {
            WatchlistPerformanceLog.mark("tmdb.watch_providers.request_joined id=\(item.id) region=\(country)")
            return try await request.value
        }
        let request = Task { try await client.fetchWatchProvidersUncached(for: item, country: country) }
        inFlight[key] = request
        do {
            let result = try await request.value
            if let result {
                values[key] = CachedValue(result: result, expiresAt: .now.addingTimeInterval(lifetime))
                WatchlistPerformanceLog.mark("tmdb.watch_providers.cache_store id=\(item.id) region=\(country)")
            }
            inFlight[key] = nil
            return result
        } catch {
            inFlight[key] = nil
            throw error
        }
    }
}
protocol MediaSearching: Sendable {
    func searchMovies(query: String) async throws -> [MediaItem]
    func searchTelevision(query: String) async throws -> [MediaItem]
}

actor TMDBClient: MediaSearching {
    private let accessToken: String
    private let session: URLSession
    private let baseURL = URL(string: "https://api.themoviedb.org/3")!

    init(accessToken: String, session: URLSession = .shared) {
        self.accessToken = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        self.session = session
    }

    /// One-way cache identity; exposes no bearer-token material.
    func accessTokenFingerprint() -> String {
        SHA256.hash(data: Data(accessToken.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    func validateAccessToken() async throws {
        _ = try await fetch(path: "/configuration", as: TMDBAPIConfiguration.self, queryItems: [])
    }

    func searchMovies(query: String) async throws -> [MediaItem] {
        try await search(query: query, kind: .movie)
    }

    func searchTelevision(query: String) async throws -> [MediaItem] {
        try await search(query: query, kind: .television)
    }

    func nowPlayingMovies() async throws -> [MediaItem] {
        let response = try await fetch(
            path: "/movie/now_playing",
            as: TMDBPagedMediaResponse.self,
            queryItems: [
                URLQueryItem(name: "language", value: "en-US"),
                URLQueryItem(name: "region", value: "SE"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        return allowed(response.results)
    }

    func upcomingMovies() async throws -> [MediaItem] {
        let response = try await fetch(
            path: "/movie/upcoming",
            as: TMDBPagedMediaResponse.self,
            queryItems: [
                URLQueryItem(name: "language", value: "en-US"),
                URLQueryItem(name: "region", value: "SE"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        return allowed(response.results)
    }


    func upcomingDigitalMovies(from date: Date = .now) async throws -> [MediaItem] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"

        let response = try await fetch(
            path: "/discover/movie",
            as: TMDBPagedMediaResponse.self,
            queryItems: [
                URLQueryItem(name: "language", value: "en-US"),
                URLQueryItem(name: "region", value: "SE"),
                URLQueryItem(name: "with_release_type", value: "4"),
                URLQueryItem(name: "release_date.gte", value: formatter.string(from: date)),
                URLQueryItem(name: "sort_by", value: "release_date.asc"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        return allowed(response.results)
    }

    func upcomingTelevisionPremieres(from date: Date = .now) async throws -> [MediaItem] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"

        let response = try await fetch(
            path: "/discover/tv",
            as: TMDBPagedMediaResponse.self,
            queryItems: [
                URLQueryItem(name: "language", value: "en-US"),
                URLQueryItem(name: "first_air_date.gte", value: formatter.string(from: date)),
                URLQueryItem(name: "sort_by", value: "first_air_date.asc"),
                URLQueryItem(name: "include_null_first_air_dates", value: "false"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        return allowed(response.results)
    }

    /// Recently released movies with subscription streaming availability in Sweden.
    func newlyStreamingMovies(from date: Date = .now, region: String = "SE") async throws -> [MediaItem] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: date)
        let response = try await fetch(
            path: "/discover/movie",
            as: TMDBPagedMediaResponse.self,
            queryItems: [
                URLQueryItem(name: "language", value: "en-US"),
                URLQueryItem(name: "region", value: region),
                URLQueryItem(name: "watch_region", value: region),
                URLQueryItem(name: "with_watch_monetization_types", value: "flatrate"),
                URLQueryItem(name: "release_date.lte", value: today),
                URLQueryItem(name: "release_date.gte", value: Calendar(identifier: .gregorian).date(byAdding: .day, value: -45, to: date).map { formatter.string(from: $0) } ?? today),
                URLQueryItem(name: "sort_by", value: "release_date.desc"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        return allowed(response.results)
    }

    /// Recently premiered television with subscription streaming availability in Sweden.
    func newlyStreamingTelevision(from date: Date = .now, region: String = "SE") async throws -> [MediaItem] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: date)
        let since = Calendar(identifier: .gregorian).date(byAdding: .day, value: -45, to: date).map { formatter.string(from: $0) } ?? today
        let response = try await fetch(
            path: "/discover/tv",
            as: TMDBPagedMediaResponse.self,
            queryItems: [
                URLQueryItem(name: "language", value: "en-US"),
                URLQueryItem(name: "watch_region", value: region),
                URLQueryItem(name: "with_watch_monetization_types", value: "flatrate"),
                URLQueryItem(name: "first_air_date.gte", value: since),
                URLQueryItem(name: "first_air_date.lte", value: today),
                URLQueryItem(name: "sort_by", value: "first_air_date.desc"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        return allowed(response.results)
    }

    func hiddenGems() async throws -> [MediaItem] {
        async let movies: TMDBPagedMediaResponse = fetch(
            path: "/discover/movie",
            as: TMDBPagedMediaResponse.self,
            queryItems: [
                URLQueryItem(name: "language", value: "en-US"),
                URLQueryItem(name: "sort_by", value: "vote_average.desc"),
                URLQueryItem(name: "vote_count.gte", value: "100"),
                URLQueryItem(name: "vote_count.lte", value: "1200"),
                URLQueryItem(name: "vote_average.gte", value: "7.5"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        async let series: TMDBPagedMediaResponse = fetch(
            path: "/discover/tv",
            as: TMDBPagedMediaResponse.self,
            queryItems: [
                URLQueryItem(name: "language", value: "en-US"),
                URLQueryItem(name: "sort_by", value: "vote_average.desc"),
                URLQueryItem(name: "vote_count.gte", value: "100"),
                URLQueryItem(name: "vote_count.lte", value: "1200"),
                URLQueryItem(name: "vote_average.gte", value: "7.5"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        let moviePage = try await movies
        let seriesPage = try await series
        return allowed(moviePage.results + seriesPage.results).sorted { $0.voteAverage > $1.voteAverage }
    }

    /// Fetches US English metadata first, then falls back to TMDB's generic
    /// English record when the preferred response has no poster. This keeps
    /// catalogue copy in English while allowing artwork lookup to be more resilient.
    func details(for item: MediaItem) async throws -> MediaItem {
        let path = "/\(item.kind.tmdbPath)/\(item.id)"
        let localized = try await fetch(
            path: path,
            as: MediaItem.self,
            queryItems: [URLQueryItem(name: "language", value: "en-US")]
        )

        func hasValue(_ value: String?) -> Bool {
            value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        }

        // Poster artwork is the required asset for imported library rows.
        // Do not make a second network request just because an optional backdrop
        // or overview is absent: many valid TMDB titles have no backdrop, and
        // repeating that lookup across a large import makes artwork hydration
        // needlessly slow.
        guard TMDBArtworkPath.normalized(localized.posterPath) == nil else {
            return localized
        }

        let fallback = try await fetch(
            path: path,
            as: MediaItem.self,
            queryItems: [URLQueryItem(name: "language", value: "en")]
        )

        return MediaItem(
            id: item.id,
            kind: item.kind,
            title: hasValue(localized.title) ? localized.title : fallback.title,
            overview: hasValue(localized.overview) ? localized.overview : fallback.overview,
            posterPath: TMDBArtworkPath.normalized(localized.posterPath) ?? TMDBArtworkPath.normalized(fallback.posterPath),
            backdropPath: TMDBArtworkPath.normalized(localized.backdropPath) ?? TMDBArtworkPath.normalized(fallback.backdropPath),
            releaseDate: hasValue(localized.releaseDate) ? localized.releaseDate : fallback.releaseDate,
            voteAverage: localized.voteAverage > 0 ? localized.voteAverage : fallback.voteAverage,
            originalLanguage: localized.originalLanguage ?? fallback.originalLanguage,
            originCountry: localized.originCountry ?? fallback.originCountry,
            isAdult: localized.isAdult || fallback.isAdult
        )
    }

    func titleDetails(for item: MediaItem) async throws -> TMDBTitleDetails {
        try await fetch(
            path: "/\(item.kind.tmdbPath)/\(item.id)",
            as: TMDBTitleDetails.self,
            queryItems: [URLQueryItem(name: "language", value: "en-US")]
        )
    }

    func credits(for item: MediaItem) async throws -> TMDBCredits {
        try await fetch(
            path: "/\(item.kind.tmdbPath)/\(item.id)/credits",
            as: TMDBCredits.self,
            queryItems: [URLQueryItem(name: "language", value: "en-US")]
        )
    }

    func personDetails(id: Int) async throws -> TMDBPersonDetails {
        try await fetch(path: "/person/\(id)", as: TMDBPersonDetails.self,
                        queryItems: [URLQueryItem(name: "language", value: "en-US")])
    }

    func personCombinedCredits(id: Int) async throws -> TMDBPersonCombinedCredits {
        try await fetch(path: "/person/\(id)/combined_credits", as: TMDBPersonCombinedCredits.self,
                        queryItems: [URLQueryItem(name: "language", value: "en-US")])
    }

    func similarTitles(to item: MediaItem) async throws -> [MediaItem] {
        let response = try await fetch(
            path: "/\(item.kind.tmdbPath)/\(item.id)/similar",
            as: TMDBPagedMediaResponse.self,
            queryItems: [
                URLQueryItem(name: "language", value: "en-US"),
                URLQueryItem(name: "page", value: "1")
            ]
        )
        return allowed(response.results.filter { $0.id != item.id })
    }


    func reviews(for item: MediaItem, page: Int = 1) async throws -> TMDBReviewPage {
        try await fetch(
            path: "/\(item.kind.tmdbPath)/\(item.id)/reviews",
            as: TMDBReviewPage.self,
            queryItems: [
                URLQueryItem(name: "language", value: "en-US"),
                URLQueryItem(name: "page", value: String(max(1, page)))
            ]
        )
    }


    func videos(for item: MediaItem) async throws -> [TMDBVideo] {
        let response = try await fetch(
            path: "/\(item.kind.tmdbPath)/\(item.id)/videos",
            as: TMDBVideoPage.self,
            queryItems: [
                URLQueryItem(name: "language", value: "en-US")
            ]
        )
        return response.results.sorted { lhs, rhs in
            if lhs.isPreferredTrailer != rhs.isPreferredTrailer {
                return lhs.isPreferredTrailer
            }
            return lhs.publishedAt > rhs.publishedAt
        }
    }


    func watchProviders(for item: MediaItem, country: String = "SE") async throws -> TMDBWatchProviderResult? {
        try await TMDBWatchProviderCache.shared.load(for: item, country: country, using: self)
    }

    fileprivate func fetchWatchProvidersUncached(for item: MediaItem, country: String) async throws -> TMDBWatchProviderResult? {
        let response = try await fetch(
            path: "/\(item.kind.tmdbPath)/\(item.id)/watch/providers",
            as: TMDBWatchProviderResponse.self,
            queryItems: []
        )
        return response.results[country]
    }

    func availableWatchProviders(for mediaType: String, country: String) async throws -> [TMDBWatchProvider] {
        let response = try await fetch(
            path: "/watch/providers/\(mediaType)",
            as: TMDBWatchProviderCatalog.self,
            queryItems: [
                URLQueryItem(name: "watch_region", value: country),
                URLQueryItem(name: "language", value: "en-US")
            ]
        )
        return response.results.sorted { $0.displayPriority < $1.displayPriority }
    }

    func televisionDetails(id: Int) async throws -> TVSeriesDetails {
        try await TMDBSeriesDetailsCache.shared.load(
            seriesID: id,
            accessToken: accessToken,
            using: self
        )
    }

    /// Performs the underlying request for the shared series-details cache.
    fileprivate func fetchTelevisionDetailsUncached(id: Int) async throws -> TVSeriesDetails {
        try await fetch(
            path: "/tv/\(id)",
            as: TVSeriesDetails.self
        )
    }

    func televisionSeason(id: Int, seasonNumber: Int) async throws -> TVSeasonDetails {
        try await fetch(
            path: "/tv/\(id)/season/\(seasonNumber)",
            as: TVSeasonDetails.self
        )
    }

    private func fetch<Response: Decodable & Sendable>(
        path: String,
        as responseType: Response.Type,
        queryItems: [URLQueryItem] = [
            URLQueryItem(name: "language", value: "en-US")
        ]
    ) async throws -> Response {
        guard !accessToken.isEmpty else { throw TMDBError.missingAccessToken }

        var components = URLComponents(
            url: baseURL.appending(path: path),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = queryItems
        guard let url = components?.url else { throw TMDBError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let requestStart = ProcessInfo.processInfo.systemUptime
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            WatchlistPerformanceLog.measure("tmdb.request.cancelled path=\(path)", since: requestStart)
            throw CancellationError()
        } catch {
            WatchlistPerformanceLog.measure(
                "tmdb.request.failed path=\(path) error=\(error.localizedDescription)",
                since: requestStart
            )
            throw error
        }

        let networkDuration = ProcessInfo.processInfo.systemUptime - requestStart
        guard let httpResponse = response as? HTTPURLResponse else {
            WatchlistPerformanceLog.measure("tmdb.request.invalid_response path=\(path)", since: requestStart)
            throw TMDBError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            WatchlistPerformanceLog.measure(
                "tmdb.request.http_error path=\(path) status=\(httpResponse.statusCode)",
                since: requestStart
            )
            throw TMDBError.httpStatus(httpResponse.statusCode)
        }
        WatchlistPerformanceLog.measure(
            "tmdb.network.complete path=\(path) status=\(httpResponse.statusCode) bytes=\(data.count)",
            since: requestStart
        )

        let decodeStart = ProcessInfo.processInfo.systemUptime
        do {
            let decoded = try JSONDecoder().decode(responseType, from: data)
            WatchlistPerformanceLog.measure(
                "tmdb.decode.complete path=\(path) bytes=\(data.count)",
                since: decodeStart
            )
            WatchlistPerformanceLog.mark(
                "tmdb.total.complete path=\(path) network=\(String(format: "%.3f", networkDuration))s"
            )
            return decoded
        } catch {
            WatchlistPerformanceLog.measure(
                "tmdb.decode.failed path=\(path) bytes=\(data.count)",
                since: decodeStart
            )
            throw TMDBError.decodingFailed
        }
    }

    func popularTitles() async throws -> [MediaItem] {
        async let movies: TMDBPagedMediaResponse = fetch(
            path: "/movie/popular", as: TMDBPagedMediaResponse.self,
            queryItems: [URLQueryItem(name: "language", value: "en-US"),
                         URLQueryItem(name: "page", value: "1")]
        )
        async let series: TMDBPagedMediaResponse = fetch(
            path: "/tv/popular", as: TMDBPagedMediaResponse.self,
            queryItems: [URLQueryItem(name: "language", value: "en-US"),
                         URLQueryItem(name: "page", value: "1")]
        )
        let moviePage = try await movies
        let seriesPage = try await series
        return allowed(moviePage.results + seriesPage.results)
            .sorted { $0.voteAverage > $1.voteAverage }
    }

    func trendingThisWeek() async throws -> [MediaItem] {
        let payload = try await fetch(
            path: "/trending/all/week",
            as: TMDBSearchResponse.self,
            queryItems: [URLQueryItem(name: "language", value: "en-US")]
        )
        return allowed(payload.results.compactMap { result in
            guard let kind = result.mediaKind else { return nil }
            return result.asMediaItem(kind: kind)
        })
    }

    private func allowed(_ items: [MediaItem]) -> [MediaItem] {
        items
            .filter(\.isAllowedForDiscovery)
            .map { item in
                MediaItem(
                    id: item.id,
                    kind: item.kind,
                    title: item.title,
                    overview: item.overview,
                    posterPath: TMDBArtworkPath.normalized(item.posterPath),
                    backdropPath: TMDBArtworkPath.normalized(item.backdropPath),
                    releaseDate: item.releaseDate,
                    voteAverage: item.voteAverage,
                    originalLanguage: item.originalLanguage,
                    originCountry: item.originCountry,
                    isAdult: item.isAdult
                )
            }
    }

    private func search(query: String, kind: MediaKind) async throws -> [MediaItem] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return [] }
        guard !accessToken.isEmpty else { throw TMDBError.missingAccessToken }

        var components = URLComponents(
            url: baseURL.appending(path: "/search/\(kind.tmdbPath)"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "query", value: trimmedQuery),
            URLQueryItem(name: "language", value: "en-US"),
            URLQueryItem(name: "region", value: "SE"),
            URLQueryItem(name: "include_adult", value: "false"),
            URLQueryItem(name: "page", value: "1")
        ]

        guard let url = components?.url else { throw TMDBError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let requestStart = ProcessInfo.processInfo.systemUptime
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            WatchlistPerformanceLog.measure("tmdb.search.cancelled path=/search/\(kind.tmdbPath)", since: requestStart)
            throw CancellationError()
        } catch {
            WatchlistPerformanceLog.measure(
                "tmdb.search.failed path=/search/\(kind.tmdbPath) error=\(error.localizedDescription)",
                since: requestStart
            )
            throw error
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            WatchlistPerformanceLog.measure("tmdb.search.invalid_response path=/search/\(kind.tmdbPath)", since: requestStart)
            throw TMDBError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            WatchlistPerformanceLog.measure(
                "tmdb.search.http_error path=/search/\(kind.tmdbPath) status=\(httpResponse.statusCode)",
                since: requestStart
            )
            throw TMDBError.httpStatus(httpResponse.statusCode)
        }

        let networkDuration = ProcessInfo.processInfo.systemUptime - requestStart
        WatchlistPerformanceLog.measure(
            "tmdb.search.network.complete path=/search/\(kind.tmdbPath) status=\(httpResponse.statusCode) bytes=\(data.count)",
            since: requestStart
        )

        let decodeStart = ProcessInfo.processInfo.systemUptime
        do {
            let payload = try JSONDecoder().decode(TMDBSearchResponse.self, from: data)
            WatchlistPerformanceLog.measure(
                "tmdb.search.decode.complete path=/search/\(kind.tmdbPath) bytes=\(data.count)",
                since: decodeStart
            )
            WatchlistPerformanceLog.mark(
                "tmdb.search.total.complete path=/search/\(kind.tmdbPath) network=\(String(format: "%.3f", networkDuration))s"
            )
            return allowed(payload.results.map { $0.asMediaItem(kind: kind) })
        } catch {
            WatchlistPerformanceLog.measure(
                "tmdb.search.decode.failed path=/search/\(kind.tmdbPath) error=\(error.localizedDescription)",
                since: decodeStart
            )
            throw TMDBError.decodingFailed
        }
    }
}

private struct TMDBPagedMediaResponse: Decodable, Sendable {
    let results: [MediaItem]
}

private struct TMDBSearchResponse: Decodable {
    let results: [TMDBSearchResult]
}

private struct TMDBSearchResult: Decodable {
    let id: Int
    let title: String?
    let name: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let firstAirDate: String?
    let voteAverage: Double?
    let mediaType: String?
    let originalLanguage: String?
    let originCountry: [String]?
    let isAdult: Bool?

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case voteAverage = "vote_average"
        case mediaType = "media_type"
        case originalLanguage = "original_language"
        case originCountry = "origin_country"
        case isAdult = "adult"
    }

    var mediaKind: MediaKind? {
        switch mediaType {
        case "movie": .movie
        case "tv": .television
        default: nil
        }
    }

    func asMediaItem(kind: MediaKind) -> MediaItem {
        MediaItem(
            id: id,
            kind: kind,
            title: kind == .movie ? (title ?? "") : (name ?? ""),
            overview: overview ?? "",
            posterPath: posterPath,
            backdropPath: backdropPath,
            releaseDate: kind == .movie ? releaseDate : firstAirDate,
            voteAverage: voteAverage ?? 0,
            originalLanguage: originalLanguage,
            originCountry: originCountry,
            isAdult: isAdult ?? false
        )
    }
}


struct TMDBReviewPage: Decodable, Sendable {
    let page: Int
    let results: [TMDBReview]
    let totalPages: Int

    enum CodingKeys: String, CodingKey {
        case page, results
        case totalPages = "total_pages"
    }
}

struct TMDBReview: Decodable, Identifiable, Sendable {
    let id: String
    let author: String
    let authorDetails: AuthorDetails
    let content: String
    let createdAt: String
    let url: URL?

    enum CodingKeys: String, CodingKey {
        case id, author, content, url
        case authorDetails = "author_details"
        case createdAt = "created_at"
    }

    struct AuthorDetails: Decodable, Sendable {
        let rating: Double?
    }
}


struct TMDBVideoPage: Decodable, Sendable {
    let results: [TMDBVideo]
}

struct TMDBVideo: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let key: String
    let site: String
    let type: String
    let official: Bool
    let publishedAt: String

    enum CodingKeys: String, CodingKey {
        case id, name, key, site, type, official
        case publishedAt = "published_at"
    }

    var isPreferredTrailer: Bool {
        type == "Trailer" && site == "YouTube"
    }

    var playbackURL: URL? {
        switch site {
        case "YouTube":
            URL(string: "https://www.youtube.com/watch?v=\(key)")
        case "Vimeo":
            URL(string: "https://vimeo.com/\(key)")
        default:
            nil
        }
    }
}


struct TMDBTitleDetails: Decodable, Sendable {
    let genres: [TMDBGenre]
    let runtime: Int?
    let episodeRunTime: [Int]?
    let numberOfSeasons: Int?
    let numberOfEpisodes: Int?
    let voteCount: Int
    let imdbID: String?
    let tagline: String?
    let status: String?

    enum CodingKeys: String, CodingKey {
        case genres, runtime, tagline, status
        case episodeRunTime = "episode_run_time"
        case numberOfSeasons = "number_of_seasons"
        case numberOfEpisodes = "number_of_episodes"
        case voteCount = "vote_count"
        case imdbID = "imdb_id"
    }

    var displayRuntime: Int? {
        runtime ?? episodeRunTime?.first
    }
}

struct TMDBGenre: Decodable, Identifiable, Sendable {
    let id: Int
    let name: String
}

struct TMDBCredits: Decodable, Sendable {
    let cast: [TMDBCastMember]
    let crew: [TMDBCrewMember]

    private enum CodingKeys: String, CodingKey { case cast, crew }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cast = try container.decodeIfPresent([TMDBCastMember].self, forKey: .cast) ?? []
        crew = try container.decodeIfPresent([TMDBCrewMember].self, forKey: .crew) ?? []
    }
}

struct TMDBCastMember: Decodable, Identifiable, Sendable {
    let id: Int
    let name: String
    let character: String
    let profilePath: String?
    let order: Int

    enum CodingKeys: String, CodingKey {
        case id, name, character, order
        case profilePath = "profile_path"
    }

    var profileURL: URL? {
        TMDBArtworkPath.url(for: profilePath, size: "w185")
    }
}

struct TMDBCrewMember: Decodable, Identifiable, Sendable {
    let id: Int
    let name: String
    let department: String
    let job: String
    let profilePath: String?

    enum CodingKeys: String, CodingKey {
        case id, name, department, job
        case profilePath = "profile_path"
    }

    var identity: String { "\(id)-\(job)" }
    var localizedJob: String {
        switch job {
        case "Director": "Regi"
        case "Writer", "Screenplay": "Manus"
        case "Story": "Story"
        case "Creator": "Skapare"
        case "Executive Producer": "Exekutiv producent"
        default: job
        }
    }
    var profileURL: URL? {
        TMDBArtworkPath.url(for: profilePath, size: "w185")
    }

    var asCastMember: TMDBCastMember {
        TMDBCastMember(id: id, name: name, character: localizedJob, profilePath: profilePath, order: 0)
    }
}

struct TMDBWatchProviderCatalog: Decodable, Sendable {
    let results: [TMDBWatchProvider]
}

struct TMDBWatchProviderResponse: Decodable, Sendable {
    let results: [String: TMDBWatchProviderResult]
}

struct TMDBWatchProviderResult: Decodable, Sendable {
    let link: URL?
    let flatrate: [TMDBWatchProvider]?
    let free: [TMDBWatchProvider]?
    let ads: [TMDBWatchProvider]?
    let rent: [TMDBWatchProvider]?
    let buy: [TMDBWatchProvider]?

    var hasAnyProvider: Bool {
        !(flatrate ?? []).isEmpty || !(free ?? []).isEmpty ||
        !(ads ?? []).isEmpty || !(rent ?? []).isEmpty || !(buy ?? []).isEmpty
    }
}

struct TMDBWatchProvider: Decodable, Identifiable, Sendable {
    let providerID: Int
    let providerName: String
    let logoPath: String
    let displayPriority: Int

    enum CodingKeys: String, CodingKey {
        case providerID = "provider_id"
        case providerName = "provider_name"
        case logoPath = "logo_path"
        case displayPriority = "display_priority"
    }

    var id: Int { providerID }
    var logoURL: URL? {
        TMDBArtworkPath.url(for: logoPath, size: "w92")
    }
}


struct TMDBPersonDetails: Decodable, Sendable {
    let id: Int
    let name: String
    let biography: String?
    let birthday: String?
    let placeOfBirth: String?
    let profilePath: String?

    enum CodingKeys: String, CodingKey {
        case id, name, biography, birthday
        case placeOfBirth = "place_of_birth"
        case profilePath = "profile_path"
    }

    var profileURL: URL? {
        TMDBArtworkPath.url(for: profilePath, size: "w500")
    }
}

struct TMDBPersonCombinedCredits: Decodable, Sendable {
    let cast: [TMDBPersonCredit]
}

struct TMDBPersonCredit: Decodable, Identifiable, Sendable {
    let id: Int
    let mediaType: String
    let title: String?
    let name: String?
    let character: String?
    let posterPath: String?
    let releaseDate: String?
    let firstAirDate: String?

    enum CodingKeys: String, CodingKey {
        case id, title, name, character
        case mediaType = "media_type"
        case posterPath = "poster_path"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
    }

    var identity: String { "\(mediaType)-\(id)" }
    var displayTitle: String { title ?? name ?? "Unknown title" }
    var displayYear: String? {
        let raw = mediaType == "movie" ? releaseDate : firstAirDate
        return raw?.prefix(4).description
    }
    var posterURL: URL? {
        TMDBArtworkPath.url(for: posterPath, size: "w185")
    }
}


private struct TMDBAPIConfiguration: Decodable, Sendable {}
