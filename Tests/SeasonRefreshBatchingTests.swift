import XCTest
@testable import WATCHLIST

final class SeasonRefreshBatchingTests: XCTestCase {
    func testEmptyInputProducesNoBatches() {
        XCTAssertTrue(SeasonRefreshBatching.batches(of: [Int](), maximumCount: 4).isEmpty)
    }

    func testNonPositiveMaximumCountProducesNoBatches() {
        XCTAssertTrue(SeasonRefreshBatching.batches(of: [1, 2, 3], maximumCount: 0).isEmpty)
        XCTAssertTrue(SeasonRefreshBatching.batches(of: [1, 2, 3], maximumCount: -2).isEmpty)
    }

    func testInputSmallerThanLimitRemainsOneBatch() {
        XCTAssertEqual(
            SeasonRefreshBatching.batches(of: [1, 2, 3], maximumCount: 4),
            [[1, 2, 3]]
        )
    }

    func testExactMultipleProducesFullBatches() {
        XCTAssertEqual(
            SeasonRefreshBatching.batches(of: Array(1...8), maximumCount: 4),
            [[1, 2, 3, 4], [5, 6, 7, 8]]
        )
    }

    func testRemainderProducesSmallerFinalBatchWithoutDroppingOrReordering() {
        let input = Array(1...10)
        let batches = SeasonRefreshBatching.batches(of: input, maximumCount: 4)

        XCTAssertEqual(batches, [[1, 2, 3, 4], [5, 6, 7, 8], [9, 10]])
        XCTAssertTrue(batches.allSatisfy { $0.count <= 4 })
        XCTAssertEqual(batches.flatMap { $0 }, input)
    }

    func testSingleItemLimitPreservesEveryElement() {
        let input = [7, 3, 9]
        XCTAssertEqual(
            SeasonRefreshBatching.batches(of: input, maximumCount: 1),
            [[7], [3], [9]]
        )
    }
}


final class ProgressQueueRefreshSelectionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let cacheLifetime: TimeInterval = 12 * 60 * 60

    func testNewWatchingSeriesWithoutCachedEpisodesNeedsHydration() {
        XCTAssertTrue(ProgressQueueRefreshSelection.needsRefresh(
            refreshRemote: true,
            alreadyRefreshed: false,
            cachedEpisodeCount: 0,
            newestFetch: nil,
            now: now,
            cacheLifetime: cacheLifetime
        ))
    }

    func testFreshCachedSeriesDoesNotNeedHydration() {
        XCTAssertFalse(ProgressQueueRefreshSelection.needsRefresh(
            refreshRemote: true,
            alreadyRefreshed: false,
            cachedEpisodeCount: 8,
            newestFetch: now.addingTimeInterval(-60),
            now: now,
            cacheLifetime: cacheLifetime
        ))
    }

    func testStaleCachedSeriesNeedsHydration() {
        XCTAssertTrue(ProgressQueueRefreshSelection.needsRefresh(
            refreshRemote: true,
            alreadyRefreshed: false,
            cachedEpisodeCount: 8,
            newestFetch: now.addingTimeInterval(-cacheLifetime),
            now: now,
            cacheLifetime: cacheLifetime
        ))
    }

    func testAlreadyRefreshedSeriesIsNotRequestedAgain() {
        XCTAssertFalse(ProgressQueueRefreshSelection.needsRefresh(
            refreshRemote: true,
            alreadyRefreshed: true,
            cachedEpisodeCount: 0,
            newestFetch: nil,
            now: now,
            cacheLifetime: cacheLifetime
        ))
    }

    func testLocalOnlyPassNeverRequestsRemoteHydration() {
        XCTAssertFalse(ProgressQueueRefreshSelection.needsRefresh(
            refreshRemote: false,
            alreadyRefreshed: false,
            cachedEpisodeCount: 0,
            newestFetch: nil,
            now: now,
            cacheLifetime: cacheLifetime
        ))
    }
}


final class ProgressEpisodeReleaseSelectionTests: XCTestCase {
    func testMissingAirDateIsNotTreatedAsReleased() {
        XCTAssertFalse(ProgressQueueRefreshSelection.isEpisodeReleased(
            airDate: nil,
            today: "2026-12-18"
        ))
    }

    func testMalformedAirDateIsNotTreatedAsReleased() {
        XCTAssertFalse(ProgressQueueRefreshSelection.isEpisodeReleased(
            airDate: "2026-02-31",
            today: "2026-12-18"
        ))
        XCTAssertFalse(ProgressQueueRefreshSelection.isEpisodeReleased(
            airDate: "unknown",
            today: "2026-12-18"
        ))
    }

    func testFutureEpisodeIsNotTreatedAsReleased() {
        XCTAssertFalse(ProgressQueueRefreshSelection.isEpisodeReleased(
            airDate: "2026-12-19",
            today: "2026-12-18"
        ))
    }

    func testTodayAndPastEpisodesAreTreatedAsReleased() {
        XCTAssertTrue(ProgressQueueRefreshSelection.isEpisodeReleased(
            airDate: "2026-12-18",
            today: "2026-12-18"
        ))
        XCTAssertTrue(ProgressQueueRefreshSelection.isEpisodeReleased(
            airDate: "2026-12-17",
            today: "2026-12-18"
        ))
    }
}
