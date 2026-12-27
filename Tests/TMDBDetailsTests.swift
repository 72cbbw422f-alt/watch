import Foundation
import XCTest
@testable import WATCHLIST

final class TMDBDetailsTests: XCTestCase {
    func testReleaseDateFormattingUsesEnglishCalendarDate() {
        XCTAssertEqual(
            TMDBReleaseDateFormatting.displayDate(from: "1999-10-15"),
            "October 15, 1999"
        )
    }

    func testReleaseDateFormattingRejectsInvalidAndNonISOValues() {
        XCTAssertNil(TMDBReleaseDateFormatting.displayDate(from: "2026-02-30"))
        XCTAssertNil(TMDBReleaseDateFormatting.displayDate(from: "15/10/1999"))
        XCTAssertNil(TMDBReleaseDateFormatting.displayDate(from: ""))
    }

    func testDetailsUsesEnglishFallbackWhenLocalizedPosterIsMissing() async throws {
        let localized = """
        {
          "id": 550,
          "title": "Fight Club",
          "overview": "   ",
          "poster_path": "   ",
          "backdrop_path": "   ",
          "release_date": "1999-10-15",
          "vote_average": 8.4,
          "origin_country": ["SE"]
        }
        """.data(using: .utf8)!

        let fallback = """
        {
          "id": 550,
          "title": "Fight Club",
          "overview": "English overview",
          "poster_path": "/poster-en.jpg",
          "backdrop_path": "/backdrop-en.jpg",
          "release_date": "1999-10-15",
          "vote_average": 8.4,
          "origin_country": ["US"]
        }
        """.data(using: .utf8)!

        DetailsStubURLProtocol.responses = [localized, fallback]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DetailsStubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let client = TMDBClient(accessToken: "test-token", session: session)
        let item = MediaItem(id: 550, kind: .movie, title: "Fight Club", overview: "")
        let result = try await client.details(for: item)

        XCTAssertEqual(result.title, "Fight Club")
        XCTAssertEqual(result.posterPath, "/poster-en.jpg")
        XCTAssertEqual(result.backdropPath, "/backdrop-en.jpg")
        XCTAssertEqual(result.overview, "English overview")
        XCTAssertEqual(result.originCountry, ["SE"])
        XCTAssertEqual(DetailsStubURLProtocol.requestedLanguages, ["en-US", "en-US"])
    }
    
    func testTitleDetailsDecodesGenresRuntimeAndEpisodeCounts() async throws {
        let payload = """
        {
          "id": 1396,
          "genres": [
            { "id": 18, "name": "Drama" },
            { "id": 80, "name": "Crime" }
          ],
          "episode_run_time": [47, 52],
          "number_of_seasons": 5,
          "number_of_episodes": 62,
          "vote_count": 14500,
          "imdb_id": "tt0903747",
          "tagline": "All hail the king.",
          "status": "Ended"
        }
        """.data(using: .utf8)!

        DetailsStubURLProtocol.responses = [payload]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DetailsStubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let client = TMDBClient(accessToken: "test-token", session: session)
        let item = MediaItem(id: 1396, kind: .television, title: "Breaking Bad", overview: "")
        let result = try await client.titleDetails(for: item)

        XCTAssertEqual(result.genres.map { $0.name }, ["Drama", "Crime"])
        XCTAssertEqual(result.displayRuntime, 47)
        XCTAssertEqual(result.numberOfSeasons, 5)
        XCTAssertEqual(result.numberOfEpisodes, 62)
        XCTAssertEqual(result.voteCount, 14500)
        XCTAssertEqual(result.imdbID, "tt0903747")
        XCTAssertEqual(result.tagline, "All hail the king.")
        XCTAssertEqual(result.status, "Ended")
        XCTAssertEqual(DetailsStubURLProtocol.requestedLanguages, ["en-US"])
    }

    func testDetailsDoesNotFetchFallbackOnlyForMissingBackdrop() async throws {
        let localized = """
        {
          "id": 550,
          "title": "Fight Club",
          "overview": "English description",
          "poster_path": "/poster-en.jpg",
          "backdrop_path": null,
          "release_date": "1999-10-15",
          "vote_average": 8.4
        }
        """.data(using: .utf8)!

        DetailsStubURLProtocol.responses = [localized]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DetailsStubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let client = TMDBClient(accessToken: "test-token", session: session)
        let item = MediaItem(id: 550, kind: .movie, title: "Fight Club", overview: "")
        let result = try await client.details(for: item)

        XCTAssertEqual(result.posterPath, "/poster-en.jpg")
        XCTAssertNil(result.backdropPath)
        XCTAssertEqual(result.overview, "English description")
        XCTAssertEqual(DetailsStubURLProtocol.requestedLanguages, ["en-US"])
    }

    func testSeriesDetailsCacheReusesResultForSameTokenAcrossClients() async throws {
        let payload = """
        {
          "id": 1396,
          "seasons": []
        }
        """.data(using: .utf8)!

        DetailsStubURLProtocol.responses = [payload]
        let cache = TMDBSeriesDetailsCache()

        func makeClient() -> TMDBClient {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [DetailsStubURLProtocol.self]
            return TMDBClient(accessToken: "same-token", session: URLSession(configuration: configuration))
        }

        let first = try await cache.load(seriesID: 1396, accessToken: "same-token", using: makeClient())
        let second = try await cache.load(seriesID: 1396, accessToken: "same-token", using: makeClient())

        XCTAssertEqual(first.id, 1396)
        XCTAssertEqual(second.id, 1396)
    }

    func testSeriesDetailsCacheSeparatesDifferentTokens() async throws {
        let firstPayload = """
        {
          "id": 1396,
          "seasons": []
        }
        """.data(using: .utf8)!
        let secondPayload = """
        {
          "id": 1400,
          "seasons": []
        }
        """.data(using: .utf8)!

        DetailsStubURLProtocol.responses = [firstPayload, secondPayload]
        let cache = TMDBSeriesDetailsCache()

        func makeClient(token: String) -> TMDBClient {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [DetailsStubURLProtocol.self]
            return TMDBClient(accessToken: token, session: URLSession(configuration: configuration))
        }

        let first = try await cache.load(seriesID: 1396, accessToken: "token-one", using: makeClient(token: "token-one"))
        let second = try await cache.load(seriesID: 1396, accessToken: "token-two", using: makeClient(token: "token-two"))

        XCTAssertEqual(first.id, 1396)
        XCTAssertEqual(second.id, 1400)
    }


    func testSeriesDetailsCacheCoalescesConcurrentRequests() async throws {
        let payload = """
        {
          "id": 1396,
          "seasons": []
        }
        """.data(using: .utf8)!

        DetailsStubURLProtocol.responses = [payload]
        DetailsStubURLProtocol.responseDelay = 0.2
        let cache = TMDBSeriesDetailsCache()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DetailsStubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer {
            session.invalidateAndCancel()
            DetailsStubURLProtocol.responseDelay = 0
        }
        let client = TMDBClient(accessToken: "coalesce-token", session: session)

        async let first = cache.load(seriesID: 1396, accessToken: "coalesce-token", using: client)
        async let second = cache.load(seriesID: 1396, accessToken: "coalesce-token", using: client)
        let (firstResult, secondResult) = try await (first, second)

        XCTAssertEqual(firstResult.id, 1396)
        XCTAssertEqual(secondResult.id, 1396)
        XCTAssertEqual(DetailsStubURLProtocol.requestCount, 1)
    }

    func testSeriesDetailsCacheRetriesAfterFailedRequest() async throws {
        let payload = """
        {
          "id": 1396,
          "seasons": []
        }
        """.data(using: .utf8)!

        // The first response is deliberately invalid JSON; the second is valid.
        DetailsStubURLProtocol.responses = [Data(), payload]
        let cache = TMDBSeriesDetailsCache()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DetailsStubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let client = TMDBClient(accessToken: "retry-token", session: session)

        do {
            _ = try await cache.load(seriesID: 1396, accessToken: "retry-token", using: client)
            XCTFail("Expected the first request to fail decoding")
        } catch {
            // Expected: a failed request must not poison the in-flight entry.
        }

        let recovered = try await cache.load(seriesID: 1396, accessToken: "retry-token", using: client)
        XCTAssertEqual(recovered.id, 1396)
    }

}

private final class DetailsStubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var storedResponses: [Data] = []
    private static var storedLanguages: [String] = []
    private static var storedRequestCount = 0
    private static var storedResponseDelay: TimeInterval = 0

    static var responses: [Data] {
        get { lock.lock(); defer { lock.unlock() }; return storedResponses }
        set {
            lock.lock()
            defer { lock.unlock() }
            storedResponses = newValue
            storedLanguages = []
            storedRequestCount = 0
        }
    }


    static var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return storedRequestCount
    }

    static var responseDelay: TimeInterval {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedResponseDelay
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            storedResponseDelay = newValue
        }
    }

    static var requestedLanguages: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storedLanguages
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.storedRequestCount += 1
        let delay = Self.storedResponseDelay
        let data = Self.storedResponses.isEmpty ? Data() : Self.storedResponses.removeFirst()
        if let url = request.url,
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let language = components.queryItems?.first(where: { $0.name == "language" })?.value {
            Self.storedLanguages.append(language)
        }
        Self.lock.unlock()
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }

        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
