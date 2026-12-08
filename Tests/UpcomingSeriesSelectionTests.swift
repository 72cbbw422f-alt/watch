import XCTest
@testable import WATCHLIST

final class UpcomingSeriesSelectionTests: XCTestCase {
    func testWatchingSeriesWithFutureEpisodeIsEligible() {
        XCTAssertTrue(
            UpcomingSeriesSelection.shouldShowDatedEpisode(
                status: .watching,
                tmdbID: 101,
                returnWatchIDs: []
            )
        )
    }

    func testMonitoringSeriesWithFutureEpisodeIsEligible() {
        XCTAssertTrue(
            UpcomingSeriesSelection.shouldShowDatedEpisode(
                status: .monitoring,
                tmdbID: 102,
                returnWatchIDs: []
            )
        )
    }

    func testCompletedSeriesIsExcludedFromDatedEpisodes() {
        XCTAssertFalse(
            UpcomingSeriesSelection.shouldShowDatedEpisode(
                status: .watched,
                tmdbID: 103,
                returnWatchIDs: []
            )
        )
    }

    func testWantToWatchSeriesIsExcludedFromDatedEpisodes() {
        XCTAssertFalse(
            UpcomingSeriesSelection.shouldShowDatedEpisode(
                status: .wantToWatch,
                tmdbID: 104,
                returnWatchIDs: []
            )
        )
    }

    func testPausedAndDroppedSeriesAreExcluded() {
        for status in [LibraryStatus.onHold, .dropped] {
            XCTAssertFalse(
                UpcomingSeriesSelection.shouldShowDatedEpisode(
                    status: status,
                    tmdbID: 105,
                    returnWatchIDs: []
                )
            )
        }
    }

    func testReturnWatchSeriesIsKeptOutOfDatedSection() {
        XCTAssertFalse(
            UpcomingSeriesSelection.shouldShowDatedEpisode(
                status: .watching,
                tmdbID: 106,
                returnWatchIDs: [106]
            )
        )
    }
}
