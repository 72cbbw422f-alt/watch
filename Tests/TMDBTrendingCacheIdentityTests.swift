import XCTest
@testable import WATCHLIST

final class TMDBTrendingCacheIdentityTests: XCTestCase {
    func testAccessTokenFingerprintsAreStableForSameToken() async {
        let first = TMDBClient(accessToken: "same-token")
        let second = TMDBClient(accessToken: "same-token")

        let firstFingerprint = await first.accessTokenFingerprint()
        let secondFingerprint = await second.accessTokenFingerprint()

        XCTAssertEqual(firstFingerprint, secondFingerprint)
        XCTAssertFalse(firstFingerprint.isEmpty)
        XCTAssertFalse(firstFingerprint.contains("same-token"))
    }

    func testAccessTokenFingerprintsSeparateDifferentTokens() async {
        let first = TMDBClient(accessToken: "token-one")
        let second = TMDBClient(accessToken: "token-two")

        let firstFingerprint = await first.accessTokenFingerprint()
        let secondFingerprint = await second.accessTokenFingerprint()

        XCTAssertNotEqual(firstFingerprint, secondFingerprint)
    }
}
