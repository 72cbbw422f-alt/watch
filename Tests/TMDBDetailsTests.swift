import Foundation
import XCTest
@testable import WATCHLIST

final class TMDBDetailsTests: XCTestCase {
    func testDetailsUsesEnglishFallbackWhenLocalizedPosterIsMissing() async throws {
        let localized = """
        {
          "id": 550,
          "title": "Fight Club",
          "overview": "   ",
          "poster_path": "   ",
          "backdrop_path": "   ",
          "release_date": "1999-10-15",
          "vote_average": 8.4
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
          "vote_average": 8.4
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
        XCTAssertEqual(DetailsStubURLProtocol.requestedLanguages, ["sv-SE", "en-US"])
    }
    
    func testDetailsDoesNotFetchFallbackOnlyForMissingBackdrop() async throws {
        let localized = """
        {
          "id": 550,
          "title": "Fight Club",
          "overview": "Svensk beskrivning",
          "poster_path": "/poster-sv.jpg",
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

        XCTAssertEqual(result.posterPath, "/poster-sv.jpg")
        XCTAssertNil(result.backdropPath)
        XCTAssertEqual(result.overview, "Svensk beskrivning")
        XCTAssertEqual(DetailsStubURLProtocol.requestedLanguages, ["sv-SE"])
    }

}

private final class DetailsStubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var storedResponses: [Data] = []
    private static var storedLanguages: [String] = []

    static var responses: [Data] {
        get { lock.lock(); defer { lock.unlock() }; return storedResponses }
        set {
            lock.lock()
            defer { lock.unlock() }
            storedResponses = newValue
            storedLanguages = []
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
        let data = Self.storedResponses.isEmpty ? Data() : Self.storedResponses.removeFirst()
        if let url = request.url,
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let language = components.queryItems?.first(where: { $0.name == "language" })?.value {
            Self.storedLanguages.append(language)
        }
        Self.lock.unlock()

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
