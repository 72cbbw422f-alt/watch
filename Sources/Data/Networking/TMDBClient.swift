import Foundation

enum TMDBError: LocalizedError {
    case missingAccessToken
    case invalidResponse
    case httpStatus(Int)
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .missingAccessToken:
            "TMDB-åtkomsttoken saknas. Lägg till TMDBAccessToken i appens konfiguration."
        case .invalidResponse:
            "Servern svarade med ett ogiltigt svar."
        case .httpStatus(let status):
            "TMDB returnerade HTTP-status \(status)."
        case .decodingFailed:
            "Svaret från TMDB kunde inte läsas."
        }
    }
}

protocol MediaSearching: Sendable {
    func searchMovies(query: String) async throws -> [MediaItem]
    func searchTelevision(query: String) async throws -> [MediaItem]
}

/// Validates and normalizes TMDB's relative artwork paths before they are
/// persisted or used to decide that an artwork record is complete.
enum TMDBArtworkPath {
    static func normalized(_ value: String?) -> String? {
        guard let value else { return nil }
        let path = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard path.hasPrefix("/"),
              !path.hasPrefix("//"),
              !path.contains("\\"),
              !path.unicodeScalars.contains(where: CharacterSet.whitespacesAndNewlines.contains),
              let components = URLComponents(string: path),
              components.scheme == nil,
              components.host == nil,
              components.query == nil,
              components.fragment == nil else {
            return nil
        }

        let segments = components.path.split(separator: "/")
        guard !segments.isEmpty,
              !segments.contains("."),
              !segments.contains(".."),
              URL(string: "https://image.tmdb.org/t/p/w500\(path)") != nil else {
            return nil
        }
        return path
    }
}

actor TMDBClient: MediaSearching {
    private let accessToken: String
    private let session: URLSession
    private let baseURL = URL(string: "https://api.themoviedb.org/3")!

    init(accessToken: String, session: URLSession = .shared) {
        self.accessToken = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        self.session = session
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

    func upcomingMovies() async throws -> [MediaItem] {
        let response = try await fetch(
            path: "/movie/upcoming",
            as: TMDBPagedMediaResponse.self,
            queryItems: [
                URLQueryItem(name: "language", value: "sv-SE"),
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
                URLQueryItem(name: "language", value: "sv-SE"),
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
                URLQueryItem(name: "language", value: "sv-SE"),
                URLQueryItem(name: "first_air_date.gte", value: formatter.string(from: date)),
                URLQueryItem(name: "sort_by", value: "first_air_date.asc"),
                URLQueryItem(name: "include_null_first_air_dates", value: "false"),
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
                URLQueryItem(name: "language", value: "sv-SE"),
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
                URLQueryItem(name: "language", value: "sv-SE"),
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

    /// Fetches localized metadata first, then falls back to TMDB's English
    /// record when the localized response has no poster. Some catalogue entries
    /// have no artwork attached to the Swedish localization even though TMDB
    /// has a poster in another language.
    func details(for item: MediaItem) async throws -> MediaItem {
        let path = "/\(item.kind.tmdbPath)/\(item.id)"
        let localized = try await fetch(
            path: path,
            as: MediaItem.self,
            queryItems: [URLQueryItem(name: "language", value: "sv-SE")]
        )

        func hasValue(_ value: String?) -> Bool {
            value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        }

        // A localized record can contain a non-empty but malformed poster path.
        // Validate it like MediaItem.posterURL does before treating artwork as
        // complete; otherwise a broken path survives refresh and stays invisible.
        guard TMDBArtworkPath.normalized(localized.posterPath) == nil
                || TMDBArtworkPath.normalized(localized.backdropPath) == nil
                || !hasValue(localized.overview) else {
            return localized
        }

        let fallback = try await fetch(
            path: path,
            as: MediaItem.self,
            queryItems: [URLQueryItem(name: "language", value: "en-US")]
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
            isAdult: localized.isAdult || fallback.isAdult
        )
    }

    func credits(for item: MediaItem) async throws -> TMDBCredits {
        try await fetch(
            path: "/\(item.kind.tmdbPath)/\(item.id)/credits",
            as: TMDBCredits.self,
            queryItems: [URLQueryItem(name: "language", value: "sv-SE")]
        )
    }

    func personDetails(id: Int) async throws -> TMDBPersonDetails {
        try await fetch(path: "/person/\(id)", as: TMDBPersonDetails.self,
                        queryItems: [URLQueryItem(name: "language", value: "sv-SE")])
    }

    func personCombinedCredits(id: Int) async throws -> TMDBPersonCombinedCredits {
        try await fetch(path: "/person/\(id)/combined_credits", as: TMDBPersonCombinedCredits.self,
                        queryItems: [URLQueryItem(name: "language", value: "sv-SE")])
    }

    func similarTitles(to item: MediaItem) async throws -> [MediaItem] {
        let response = try await fetch(
            path: "/\(item.kind.tmdbPath)/\(item.id)/similar",
            as: TMDBPagedMediaResponse.self,
            queryItems: [
                URLQueryItem(name: "language", value: "sv-SE"),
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
                URLQueryItem(name: "language", value: "sv-SE")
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
        let response = try await fetch(
            path: "/\(item.kind.tmdbPath)/\(item.id)/watch/providers",
            as: TMDBWatchProviderResponse.self,
            queryItems: []
        )
        return response.results[country]
    }

    func televisionDetails(id: Int) async throws -> TVSeriesDetails {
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
            URLQueryItem(name: "language", value: "sv-SE")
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

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TMDBError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw TMDBError.httpStatus(httpResponse.statusCode)
        }

        do {
            return try JSONDecoder().decode(responseType, from: data)
        } catch {
            throw TMDBError.decodingFailed
        }
    }

    func popularTitles() async throws -> [MediaItem] {
        async let movies: TMDBPagedMediaResponse = fetch(
            path: "/movie/popular", as: TMDBPagedMediaResponse.self,
            queryItems: [URLQueryItem(name: "language", value: "sv-SE"),
                         URLQueryItem(name: "page", value: "1")]
        )
        async let series: TMDBPagedMediaResponse = fetch(
            path: "/tv/popular", as: TMDBPagedMediaResponse.self,
            queryItems: [URLQueryItem(name: "language", value: "sv-SE"),
                         URLQueryItem(name: "page", value: "1")]
        )
        let moviePage = try await movies
        let seriesPage = try await series
        return allowed(moviePage.results + seriesPage.results)
            .sorted { $0.voteAverage > $1.voteAverage }
    }

    func trendingThisWeek() async throws -> [MediaItem] {
        guard !accessToken.isEmpty else { throw TMDBError.missingAccessToken }

        var components = URLComponents(
            url: baseURL.appending(path: "/trending/all/week"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "language", value: "sv-SE")
        ]
        guard let url = components?.url else { throw TMDBError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TMDBError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw TMDBError.httpStatus(httpResponse.statusCode)
        }

        do {
            let payload = try JSONDecoder().decode(TMDBSearchResponse.self, from: data)
            return allowed(payload.results.compactMap { result in
                guard let kind = result.mediaKind else { return nil }
                return result.asMediaItem(kind: kind)
            })
        } catch {
            throw TMDBError.decodingFailed
        }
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
            URLQueryItem(name: "language", value: "sv-SE"),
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

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TMDBError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw TMDBError.httpStatus(httpResponse.statusCode)
        }

        do {
            let payload = try JSONDecoder().decode(TMDBSearchResponse.self, from: data)
            return allowed(payload.results.map { $0.asMediaItem(kind: kind) })
        } catch {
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
        guard let profilePath, !profilePath.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w185\(profilePath)")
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
        case "Story": "Berättelse"
        case "Creator": "Skapare"
        case "Executive Producer": "Exekutiv producent"
        default: job
        }
    }
    var profileURL: URL? {
        guard let profilePath, !profilePath.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w185\(profilePath)")
    }

    var asCastMember: TMDBCastMember {
        TMDBCastMember(id: id, name: name, character: localizedJob, profilePath: profilePath, order: 0)
    }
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
        URL(string: "https://image.tmdb.org/t/p/w92\(logoPath)")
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
        guard let profilePath, !profilePath.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w500\(profilePath)")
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
    var displayTitle: String { title ?? name ?? "Okänd titel" }
    var displayYear: String? {
        let raw = mediaType == "movie" ? releaseDate : firstAirDate
        return raw?.prefix(4).description
    }
    var posterURL: URL? {
        guard let posterPath, !posterPath.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w185\(posterPath)")
    }
}


private struct TMDBAPIConfiguration: Decodable, Sendable {}
