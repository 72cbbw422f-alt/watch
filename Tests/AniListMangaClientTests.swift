import Foundation
import XCTest
@testable import WATCHLIST

final class AniListMangaClientTests: XCTestCase {
    func testTrendingUsesGraphQLPostAndDecodesManga() async throws {
        AniListStubURLProtocol.configure(
            statusCode: 200,
            body: Self.responseBody
        )
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = AniListMangaClient(session: session)
        let results = try await client.trending(limit: 8)

        XCTAssertEqual(results.map(\.id), [21])
        XCTAssertEqual(results.first?.displayTitle, "Example Manga")
        XCTAssertEqual(results.first?.coverURL?.host, "s4.anilist.co")
        XCTAssertEqual(results.first?.year, 2024)
        XCTAssertEqual(AniListStubURLProtocol.lastRequest?.httpMethod, "POST")
        XCTAssertEqual(AniListStubURLProtocol.lastRequest?.url?.absoluteString, "https://graphql.anilist.co")
        XCTAssertEqual(AniListStubURLProtocol.lastRequest?.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(AniListStubURLProtocol.lastRequest?.value(forHTTPHeaderField: "Accept"), "application/json")

        let query = try XCTUnwrap(AniListStubURLProtocol.requestedQuery)
        XCTAssertTrue(query.contains("perPage: 8"))
        XCTAssertTrue(query.contains("sort: TRENDING_DESC"))
        XCTAssertTrue(query.contains("isAdult: false"))
    }

    func testTrendingClampsRequestedLimitToSupportedRange() async throws {
        AniListStubURLProtocol.configure(statusCode: 200, body: Self.responseBody)
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = AniListMangaClient(session: session)
        _ = try await client.trending(limit: 100)

        XCTAssertTrue(try XCTUnwrap(AniListStubURLProtocol.requestedQuery).contains("perPage: 25"))
    }

    func testSearchTrimsTermAndEscapesGraphQLString() async throws {
        AniListStubURLProtocol.configure(statusCode: 200, body: Self.responseBody)
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = AniListMangaClient(session: session)
        _ = try await client.search("  My \"Manga\"\\Title\nNext  ", limit: 3)

        let query = try XCTUnwrap(AniListStubURLProtocol.requestedQuery)
        XCTAssertTrue(query.contains(#"search: "My "#))
        XCTAssertTrue(query.contains(#"\"Manga\""#), "Quotes must be escaped inside the GraphQL string.")
        XCTAssertTrue(query.contains(#"\\Title Next"#), "Backslashes must be escaped inside the GraphQL string.")
        XCTAssertTrue(query.contains("perPage: 3"))
        XCTAssertTrue(query.contains("sort: SEARCH_MATCH"))
    }

    func testEmptySearchDoesNotSendNetworkRequest() async throws {
        AniListStubURLProtocol.configure(statusCode: 200, body: Self.responseBody)
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = AniListMangaClient(session: session)
        let results = try await client.search("  \n  ")

        XCTAssertTrue(results.isEmpty)
        XCTAssertNil(AniListStubURLProtocol.lastRequest)
    }

    func testNonSuccessfulHTTPStatusThrows() async throws {
        AniListStubURLProtocol.configure(statusCode: 429, body: #"{"errors":[{"message":"Rate limited"}]}"#)
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = AniListMangaClient(session: session)
        do {
            _ = try await client.trending()
            XCTFail("Expected an HTTP error")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .badServerResponse)
        }
    }

    func testMalformedGraphQLPayloadThrowsDecodingError() async throws {
        AniListStubURLProtocol.configure(statusCode: 200, body: #"{"data":{"Page":{"media":[{"id":"wrong"}]}}}"#)
        let session = makeSession()
        defer { session.invalidateAndCancel() }

        let client = AniListMangaClient(session: session)
        do {
            _ = try await client.trending()
            XCTFail("Expected a decoding error")
        } catch is DecodingError {
            // Expected: malformed response data must not be silently accepted.
        }
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AniListStubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private static let responseBody = """
    {
      "data": {
        "Page": {
          "media": [
            {
              "id": 21,
              "title": { "romaji": "Reimei", "english": "Example Manga", "native": "例" },
              "description": "A test description",
              "coverImage": {
                "large": "https://s4.anilist.co/file/anilistcdn/media/manga/cover/large/test.jpg",
                "medium": null
              },
              "averageScore": 87,
              "chapters": 42,
              "volumes": 5,
              "startDate": { "year": 2024 }
            }
          ]
        }
      }
    }
    """
}

private final class AniListStubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var storedStatusCode = 200
    private static var storedBody = Data()
    private static var storedRequest: URLRequest?
    private static var storedRequestBody = Data()

    static var lastRequest: URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return storedRequest
    }

    static var requestedQuery: String? {
        lock.lock()
        defer { lock.unlock() }
        guard let object = try? JSONSerialization.jsonObject(with: storedRequestBody) as? [String: String] else {
            return nil
        }
        return object["query"]
    }

    static func configure(statusCode: Int, body: String) {
        lock.lock()
        defer { lock.unlock() }
        storedStatusCode = statusCode
        storedBody = Data(body.utf8)
        storedRequest = nil
        storedRequestBody = Data()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let statusCode = Self.storedStatusCode
        let body = Self.storedBody
        Self.storedRequest = request
        Self.storedRequestBody = request.httpBody ?? Self.readBodyStream(request.httpBodyStream)
        Self.lock.unlock()

        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func readBodyStream(_ stream: InputStream?) -> Data {
        guard let stream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4_096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let count = stream.read(buffer, maxLength: bufferSize)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    override func stopLoading() {}
}
