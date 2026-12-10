import XCTest
@testable import WATCHLIST

final class ProgressQueueOrderingTests: XCTestCase {
    func testMoreRecentlyWatchedSeriesPrecedesOlderViewing() {
        let older = Date(timeIntervalSince1970: 1_700_000_000)
        let newer = older.addingTimeInterval(60)

        XCTAssertTrue(
            ProgressQueueOrdering.shouldPrecede(
                firstWatchedAt: newer,
                firstLibraryUpdatedAt: older,
                secondWatchedAt: older,
                secondLibraryUpdatedAt: newer
            )
        )
        XCTAssertFalse(
            ProgressQueueOrdering.shouldPrecede(
                firstWatchedAt: older,
                firstLibraryUpdatedAt: newer,
                secondWatchedAt: newer,
                secondLibraryUpdatedAt: older
            )
        )
    }

    func testSeriesWithViewingHistoryPrecedesSeriesWithoutIt() {
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)

        XCTAssertTrue(
            ProgressQueueOrdering.shouldPrecede(
                firstWatchedAt: timestamp,
                firstLibraryUpdatedAt: timestamp,
                secondWatchedAt: nil,
                secondLibraryUpdatedAt: timestamp.addingTimeInterval(86_400)
            )
        )
        XCTAssertFalse(
            ProgressQueueOrdering.shouldPrecede(
                firstWatchedAt: nil,
                firstLibraryUpdatedAt: timestamp.addingTimeInterval(86_400),
                secondWatchedAt: timestamp,
                secondLibraryUpdatedAt: timestamp
            )
        )
    }

    func testLibraryRecencyBreaksTieWhenViewingTimestampsMatchOrAreMissing() {
        let older = Date(timeIntervalSince1970: 1_700_000_000)
        let newer = older.addingTimeInterval(60)

        XCTAssertTrue(
            ProgressQueueOrdering.shouldPrecede(
                firstWatchedAt: older,
                firstLibraryUpdatedAt: newer,
                secondWatchedAt: older,
                secondLibraryUpdatedAt: older
            )
        )
        XCTAssertTrue(
            ProgressQueueOrdering.shouldPrecede(
                firstWatchedAt: nil,
                firstLibraryUpdatedAt: newer,
                secondWatchedAt: nil,
                secondLibraryUpdatedAt: older
            )
        )
    }
}
