import Foundation
import XCTest
@testable import WATCHLIST

final class TMDBTrendingCacheTests: XCTestCase {
    func testCacheReusesResponseForSameTokenAcrossClients() async throws {
        TrendingStubURLProtocol.reset(responseCount: 1)
        let cache = TMDBTrendingCache()
        let first = makeClient(token: "same-token")
        let second = makeClient(token: "same-token")
        defer { TrendingStubURLProtocol.reset(responseCount: 0) }

        let firstResult = try await cache.load(using: first)
        let secondResult = try await cache.load(using: second)

        XCTAssertTrue(firstResult.isEmpty)
        XCTAssertTrue(secondResult.isEmpty)
        XCTAssertEqual(TrendingStubURLProtocol.requestCount, 1)
    }

    func testCacheDoesNotReuseResponseAcrossDifferentTokens() async throws {
        TrendingStubURLProtocol.reset(responseCount: 2)
        let cache = TMDBTrendingCache()
        let first = makeClient(token: "token-one")
        let second = makeClient(token: "token-two")
        defer { TrendingStubURLProtocol.reset(responseCount: 0) }

        _ = try await cache.load(using: first)
        _ = try await cache.load(using: second)

        XCTAssertEqual(TrendingStubURLProtocol.requestCount, 2)
    }

    func testConcurrentLoadsWithSameTokenShareOneRequest() async throws {
        TrendingStubURLProtocol.reset(responseCount: 1, delay: 0.15)
        let cache = TMDBTrendingCache()
        let client = makeClient(token: "coalesce-token")
        defer { TrendingStubURLProtocol.reset(responseCount: 0) }

        async let first = cache.load(using: client)
        async let second = cache.load(using: client)
        let (firstResult, secondResult) = try await (first, second)

        XCTAssertTrue(firstResult.isEmpty)
        XCTAssertTrue(secondResult.isEmpty)
        XCTAssertEqual(TrendingStubURLProtocol.requestCount, 1)
    }

    private func makeClient(token: String) -> TMDBClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TrendingStubURLProtocol.self]
        return TMDBClient(accessToken: token, session: URLSession(configuration: configuration))
    }
}

private final class TrendingStubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var requests = 0
    private static var remainingResponses = 0
    private static var responseDelay: TimeInterval = 0

    static var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    static func reset(responseCount: Int, delay: TimeInterval = 0) {
        lock.lock()
        defer { lock.unlock() }
        requests = 0
        remainingResponses = responseCount
        responseDelay = delay
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests += 1
        Self.remainingResponses -= 1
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
        client?.urlProtocol(self, didLoad: Data("{\\"results\\":[]}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
