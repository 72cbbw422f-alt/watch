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

    func testMissingCacheOnlyRefreshHydratesSeriesWithoutCachedEpisodes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        XCTAssertTrue(
            ProgressQueueRefreshSelection.needsRefresh(
                refreshRemote: true,
                alreadyRefreshed: false,
                cachedEpisodeCount: 0,
                newestFetch: nil,
                now: now,
                cacheLifetime: 12 * 60 * 60,
                missingCacheOnly: true
            )
        )
    }

    func testMissingCacheOnlyRefreshDoesNotRefreshExistingCache() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        XCTAssertFalse(
            ProgressQueueRefreshSelection.needsRefresh(
                refreshRemote: true,
                alreadyRefreshed: false,
                cachedEpisodeCount: 12,
                newestFetch: now.addingTimeInterval(-86_400),
                now: now,
                cacheLifetime: 12 * 60 * 60,
                missingCacheOnly: true
            )
        )
    }

}
