import Foundation
import XCTest
@testable import WATCHLIST

final class TMDBTrendingCacheTests: XCTestCase {
    func testCacheReusesResponseForSameTokenAcrossClients() async throws {
        TrendingStubURLProtocol.reset()
        let cache = TMDBTrendingCache()
        let first = makeClient(token: "same-token")
        let second = makeClient(token: "same-token")
        defer { TrendingStubURLProtocol.reset() }

        let firstResult = try await cache.load(using: first)
        let secondResult = try await cache.load(using: second)

        XCTAssertTrue(firstResult.isEmpty)
        XCTAssertTrue(secondResult.isEmpty)
        XCTAssertEqual(TrendingStubURLProtocol.requestCount, 1)
        XCTAssertEqual(TrendingStubURLProtocol.authorizationHeaders, ["Bearer same-token"])
    }

    func testCacheDoesNotReuseResponseAcrossDifferentTokens() async throws {
        TrendingStubURLProtocol.reset()
        let cache = TMDBTrendingCache()
        let first = makeClient(token: "token-one")
        let second = makeClient(token: "token-two")
        defer { TrendingStubURLProtocol.reset() }

        _ = try await cache.load(using: first)
        _ = try await cache.load(using: second)

        XCTAssertEqual(TrendingStubURLProtocol.requestCount, 2)
        XCTAssertEqual(
            Set(TrendingStubURLProtocol.authorizationHeaders),
            Set(["Bearer token-one", "Bearer token-two"])
        )
    }

    func testConcurrentLoadsWithSameTokenShareOneRequest() async throws {
        TrendingStubURLProtocol.reset(delay: 0.15)
        let cache = TMDBTrendingCache()
        let client = makeClient(token: "coalesce-token")
        defer { TrendingStubURLProtocol.reset() }

        async let first = cache.load(using: client)
        async let second = cache.load(using: client)
        let (firstResult, secondResult) = try await (first, second)

        XCTAssertTrue(firstResult.isEmpty)
        XCTAssertTrue(secondResult.isEmpty)
        XCTAssertEqual(TrendingStubURLProtocol.requestCount, 1)
        XCTAssertEqual(TrendingStubURLProtocol.authorizationHeaders, ["Bearer coalesce-token"])
    }

    private func makeClient(token: String) -> TMDBClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TrendingStubURLProtocol.self]
        return TMDBClient(accessToken: token, session: URLSession(configuration: configuration))
    }

    func testCacheRestoresPersistedResponseInNewInstance() async throws {
        TrendingStubURLProtocol.reset()
        let suiteName = "TMDBTrendingCacheTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            TrendingStubURLProtocol.reset()
        }

        let firstCache = TMDBTrendingCache(defaults: defaults)
        let firstResult = try await firstCache.load(using: makeClient(token: "persistent-token"))

        // A new actor has no in-memory entries; it must restore the response
        // from the persistent store without issuing another network request.
        let restoredCache = TMDBTrendingCache(defaults: defaults)
        let restoredResult = try await restoredCache.load(using: makeClient(token: "persistent-token"))

        XCTAssertEqual(firstResult.count, restoredResult.count)
        XCTAssertEqual(TrendingStubURLProtocol.requestCount, 1)
        XCTAssertEqual(TrendingStubURLProtocol.authorizationHeaders, ["Bearer persistent-token"])
    }
}

private final class TrendingStubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var requests = 0
    private static var headers: [String] = []
    private static var responseDelay: TimeInterval = 0

    static var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    static var authorizationHeaders: [String] {
        lock.lock()
        defer { lock.unlock() }
        return headers
    }

    static func reset(delay: TimeInterval = 0) {
        lock.lock()
        defer { lock.unlock() }
        requests = 0
        headers = []
        responseDelay = delay
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests += 1
        if let authorization = request.value(forHTTPHeaderField: "Authorization") {
            Self.headers.append(authorization)
        }
        let delay = Self.responseDelay
        Self.lock.unlock()

        if delay > 0 { Thread.sleep(forTimeInterval: delay) }

        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{ "results": [] }"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

func testCacheRestoresPersistedResponseInNewInstance() async throws {
        TrendingStubURLProtocol.reset()
        let suiteName = "TMDBTrendingCacheTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            TrendingStubURLProtocol.reset()
        }

        let firstCache = TMDBTrendingCache(defaults: defaults)
        let firstResult = try await firstCache.load(using: makeClient(token: "persistent-token"))

        // A new actor has no in-memory entries; it must restore the response
        // from the persistent store without issuing another network request.
        let restoredCache = TMDBTrendingCache(defaults: defaults)
        let restoredResult = try await restoredCache.load(using: makeClient(token: "persistent-token"))

        XCTAssertEqual(firstResult.count, restoredResult.count)
        XCTAssertEqual(TrendingStubURLProtocol.requestCount, 1)
        XCTAssertEqual(TrendingStubURLProtocol.authorizationHeaders, ["Bearer persistent-token"])
    }

}
