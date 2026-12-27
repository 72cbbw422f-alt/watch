import Foundation
import XCTest
@testable import WATCHLIST

final class MDBListClientTests: XCTestCase {
    func testAPIKeyValidationUsesAccountEndpoint() async throws {
        MDBListStubURLProtocol.configure(statusCode: 200, body: #"{"username":"test-user"}"#)
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = MDBListClient(apiKey: "test-key", session: session)
        try await client.validateAPIKey()

        XCTAssertEqual(MDBListStubURLProtocol.lastRequest?.url?.path, "/user")
        XCTAssertEqual(URLComponents(url: try XCTUnwrap(MDBListStubURLProtocol.lastRequest?.url), resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "apikey" })?.value, "test-key")
    }

    func testMovieRatingsUseDocumentedTMDBLookupAndDecodeSources() async throws {
        MDBListStubURLProtocol.configure(
            statusCode: 200,
            body: """
            {
              "ratings": [
                { "source": "imdb", "value": "8.8", "score": 8.8, "votes": 2400000, "url": "https://www.imdb.com/title/tt0137523/" },
                { "source": "metacritic", "value": 67, "score": 67, "votes": 55, "url": null },
                { "source": "rottentomatoes", "value": "79%", "score": 79, "votes": 310, "url": "https://www.rottentomatoes.com/m/fight_club" }
              ]
            }
            """
        )
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = MDBListClient(apiKey: "test-key", session: session)
        let item = MediaItem(id: 550, kind: .movie, title: "Fight Club", overview: "")
        let ratings = try await client.ratings(for: item)

        XCTAssertEqual(MDBListStubURLProtocol.lastRequest?.url?.path, "/tmdb/movie/550/")
        XCTAssertEqual(URLComponents(url: try XCTUnwrap(MDBListStubURLProtocol.lastRequest?.url), resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "apikey" })?.value, "test-key")
        XCTAssertEqual(ratings.map(\.source), ["imdb", "metacritic", "rottentomatoes"])
        XCTAssertEqual(ratings[0].displaySource, "IMDb")
        XCTAssertEqual(ratings[0].displayValue, "8.8")
        XCTAssertEqual(ratings[0].votes, 2_400_000)
        XCTAssertEqual(ratings[1].displayValue, "67")
        XCTAssertNil(ratings[1].url)
    }

    func testRatingScaleLabelsPreserveProviderNativeValues() throws {
        let payload = """
        [
          {"source":"imdb","value":"8.8","score":8.8},
          {"source":"letterboxd","value":"4.2","score":4.2},
          {"source":"metacritic","value":"67","score":67},
          {"source":"rottentomatoes","value":"79%","score":79},
          {"source":"tmdb","value":"84","score":8.4},
          {"source":"trakt","value":"55","score":5.5},
          {"source":"unknownsource","value":"A+","score":null}
        ]
        """.data(using: .utf8)!

        let ratings = try JSONDecoder().decode([MDBListRating].self, from: payload)

        XCTAssertEqual(ratings.map(\.displayValue), ["8.8", "4.2", "67", "79%", "8.4", "5.5", "A+"])
        XCTAssertEqual(ratings.map(\.scaleLabel), ["AV 10", "AV 5", "AV 100", "POSITIVA", "AV 10", "AV 10", nil])
    }

    func testWhitespaceOnlyRatingValueFallsBackToNumericScore() throws {
        let payload = #"{"source":"imdb","value":"   ","score":7.6}"#.data(using: .utf8)!
        let rating = try JSONDecoder().decode(MDBListRating.self, from: payload)

        XCTAssertEqual(rating.displayValue, "7.6")
        XCTAssertEqual(rating.scaleLabel, "AV 10")
    }

    func testTelevisionUsesShowMediaType() async throws {
        MDBListStubURLProtocol.configure(statusCode: 200, body: #"{"ratings":[]}"#)
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = MDBListClient(apiKey: "test-key", session: session)
        let item = MediaItem(id: 1396, kind: .television, title: "Breaking Bad", overview: "")
        _ = try await client.ratings(for: item)

        XCTAssertEqual(MDBListStubURLProtocol.lastRequest?.url?.path, "/tmdb/show/1396/")
    }

    func testSourcesWithoutAnyRatingValueAreOmitted() async throws {
        MDBListStubURLProtocol.configure(
            statusCode: 200,
            body: """
            {
              "ratings": [
                { "source": "imdb", "value": null, "score": null, "votes": null, "url": null },
                { "source": "trakt", "value": " ", "score": null, "votes": 0, "url": null },
                { "source": "metacritic", "value": 72, "score": 72, "votes": 40, "url": null }
              ]
            }
            """
        )
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = MDBListClient(apiKey: "test-key", session: session)
        let item = MediaItem(id: 550, kind: .movie, title: "Fight Club", overview: "")
        let ratings = try await client.ratings(for: item)

        XCTAssertEqual(ratings.map(\.source), ["metacritic"])
        XCTAssertEqual(ratings.first?.displayValue, "72")
    }

    func testUnauthorizedResponsePreservesUsefulAPIError() async throws {
        MDBListStubURLProtocol.configure(statusCode: 401, body: #"{"error":"Invalid API key"}"#)
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = MDBListClient(apiKey: "bad-key", session: session)
        let item = MediaItem(id: 550, kind: .movie, title: "Fight Club", overview: "")

        do {
            _ = try await client.ratings(for: item)
            XCTFail("Expected an authorization error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("rejected the API key"))
        }
    }

    func testRateLimitErrorIncludesRetryAfterWhenProvided() async throws {
        MDBListStubURLProtocol.configure(
            statusCode: 429,
            body: #"{"error":"API rate limit exceeded!"}"#,
            headers: ["Retry-After": "45"]
        )
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = MDBListClient(apiKey: "test-key", session: session)
        let item = MediaItem(id: 550, kind: .movie, title: "Fight Club", overview: "")

        do {
            _ = try await client.ratings(for: item)
            XCTFail("Expected a rate-limit error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("45 seconds"))
        }
    }

    func testRateLimitErrorParsesHTTPDateRetryAfter() async throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
        let retryDate = Date(timeIntervalSinceNow: 180)
        let retryHeader = try XCTUnwrap(formatter.string(from: retryDate))

        MDBListStubURLProtocol.configure(
            statusCode: 429,
            body: #"{"error":"API rate limit exceeded!"}"#,
            headers: ["Retry-After": retryHeader]
        )
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = MDBListClient(apiKey: "test-key", session: session)
        let item = MediaItem(id: 550, kind: .movie, title: "Fight Club", overview: "")

        do {
            _ = try await client.ratings(for: item)
            XCTFail("Expected a rate-limit error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("seconds"))
        }
    }

    func testMissingAPIKeyDoesNotSendRequest() async throws {
        MDBListStubURLProtocol.configure(statusCode: 200, body: #"{"ratings":[]}"#)
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = MDBListClient(apiKey: "  ", session: session)
        let item = MediaItem(id: 550, kind: .movie, title: "Fight Club", overview: "")

        do {
            _ = try await client.ratings(for: item)
            XCTFail("Expected a missing-key error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("is missing"))
        }
        XCTAssertNil(MDBListStubURLProtocol.lastRequest)
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MDBListStubURLProtocol.self]
        return URLSession(configuration: configuration)
    }
}

private final class MDBListStubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var storedStatusCode = 200
    private static var storedBody = Data()
    private static var storedRequest: URLRequest?
    private static var storedHeaders: [String: String] = [:]

    static var lastRequest: URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return storedRequest
    }

    static func configure(statusCode: Int, body: String, headers: [String: String] = [:]) {
        lock.lock()
        defer { lock.unlock() }
        storedStatusCode = statusCode
        storedBody = Data(body.utf8)
        storedHeaders = headers
        storedRequest = nil
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let statusCode = Self.storedStatusCode
        let body = Self.storedBody
        let headers = Self.storedHeaders.merging(["Content-Type": "application/json"]) { current, _ in current }
        Self.storedRequest = request
        Self.lock.unlock()

        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
