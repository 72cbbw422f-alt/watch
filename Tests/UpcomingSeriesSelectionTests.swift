import XCTest
@testable import WATCHLIST

final class UpcomingSeriesSelectionTests: XCTestCase {
    func testReturnWatchRefreshRunsWhenNeverChecked() {
        XCTAssertTrue(
            UpcomingSeriesSelection.shouldRefreshReturnWatch(
                lastCheckedAt: nil,
                now: Date(timeIntervalSince1970: 1_800_000_000)
            )
        )
    }

    func testReturnWatchRefreshWaitsUntilTwentyFourHourBoundary() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let recentCheck = now.timeIntervalSince1970 - (24 * 60 * 60 - 1)
        let oldCheck = now.timeIntervalSince1970 - (24 * 60 * 60)

        XCTAssertFalse(
            UpcomingSeriesSelection.shouldRefreshReturnWatch(
                lastCheckedAt: recentCheck,
                now: now
            )
        )
        XCTAssertTrue(
            UpcomingSeriesSelection.shouldRefreshReturnWatch(
                lastCheckedAt: oldCheck,
                now: now
            )
        )
    }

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

    func testFormatsDateInSwedishWithoutChangingCalendarDay() {
        XCTAssertEqual(
            UpcomingDateFormatting.displayDate(from: "2026-12-08"),
            "tisdag 8 december"
        )
    }

    func testFormatsLeapDay() {
        XCTAssertEqual(
            UpcomingDateFormatting.displayDate(from: "2024-02-29"),
            "torsdag 29 februari"
        )
    }

    func testRejectsInvalidOrNonISODateValues() {
        XCTAssertNil(UpcomingDateFormatting.displayDate(from: "2026-02-30"))
        XCTAssertNil(UpcomingDateFormatting.displayDate(from: "08/12/2026"))
        XCTAssertNil(UpcomingDateFormatting.displayDate(from: ""))
    }

    func testUpcomingDateComparisonIncludesToday() {
        XCTAssertTrue(UpcomingDateFormatting.isOnOrAfter("2026-12-08", today: "2026-12-08"))
        XCTAssertTrue(UpcomingDateFormatting.isOnOrAfter("2026-12-09", today: "2026-12-08"))
        XCTAssertFalse(UpcomingDateFormatting.isOnOrAfter("2026-12-07", today: "2026-12-08"))
    }

    func testUpcomingDateComparisonRejectsMalformedDates() {
        XCTAssertFalse(UpcomingDateFormatting.isOnOrAfter("2026-02-30", today: "2026-02-28"))
        XCTAssertFalse(UpcomingDateFormatting.isOnOrAfter("2026-03-01", today: "2026-02-30"))
        XCTAssertFalse(UpcomingDateFormatting.isOnOrAfter("2026/03/01", today: "2026-02-28"))
    }

    func testAiredEpisodeDateComparisonIncludesTodayAndPastDates() {
        XCTAssertTrue(UpcomingDateFormatting.isOnOrBefore("2026-12-07", today: "2026-12-08"))
        XCTAssertTrue(UpcomingDateFormatting.isOnOrBefore("2026-12-08", today: "2026-12-08"))
        XCTAssertFalse(UpcomingDateFormatting.isOnOrBefore("2026-12-09", today: "2026-12-08"))
    }

    func testAiredEpisodeDateComparisonRejectsMalformedDates() {
        XCTAssertFalse(UpcomingDateFormatting.isOnOrBefore("2026-02-30", today: "2026-03-01"))
        XCTAssertFalse(UpcomingDateFormatting.isOnOrBefore("2026-03-01", today: "2026-02-30"))
        XCTAssertFalse(UpcomingDateFormatting.isOnOrBefore("2026/02/28", today: "2026-03-01"))
        XCTAssertFalse(UpcomingDateFormatting.isOnOrBefore("", today: "2026-03-01"))
    }

    func testUpcomingDateComparisonHandlesYearBoundary() {
        XCTAssertTrue(UpcomingDateFormatting.isOnOrAfter("2027-01-01", today: "2026-12-31"))
        XCTAssertFalse(UpcomingDateFormatting.isOnOrAfter("2026-12-30", today: "2026-12-31"))
    }
    func testHighestWatchedSeasonIncludesCurrentProgressAndViewingHistory() {
        XCTAssertEqual(
            UpcomingSeriesSelection.highestWatchedSeason(
                progressSeasonNumbers: [1, 2],
                historySeasonNumbers: [3]
            ),
            3
        )
    }

    func testHighestWatchedSeasonUsesHistoryAfterProgressWasReset() {
        XCTAssertEqual(
            UpcomingSeriesSelection.highestWatchedSeason(
                progressSeasonNumbers: [],
                historySeasonNumbers: [1, 2, 4]
            ),
            4
        )
    }

    func testHighestWatchedSeasonDefaultsToZeroWhenNoViewingExists() {
        XCTAssertEqual(
            UpcomingSeriesSelection.highestWatchedSeason(
                progressSeasonNumbers: [],
                historySeasonNumbers: []
            ),
            0
        )
    }

    func testReturnWatchOnlyReactivatesCompletedSeries() {
        XCTAssertTrue(UpcomingSeriesSelection.shouldReactivateReturnWatch(status: .watched))
        for status in [LibraryStatus.wantToWatch, .monitoring, .watching, .onHold, .dropped] {
            XCTAssertFalse(UpcomingSeriesSelection.shouldReactivateReturnWatch(status: status))
        }
    }

    func testReactivatesWhenNewSeasonHasAlreadyStarted() {
        let season = TVSeason(
            id: 300,
            name: "Season 3",
            overview: "",
            seasonNumber: 3,
            episodeCount: 8,
            posterPath: nil,
            airDate: "2026-11-20"
        )

        XCTAssertEqual(
            UpcomingSeriesSelection.announcedSeasonToReactivate(
                in: [season],
                highestWatchedSeason: 2
            )?.seasonNumber,
            3
        )
    }

    func testReactivatesWhenNewSeasonIsAnnouncedForFuture() {
        let season = TVSeason(
            id: 400,
            name: "Season 4",
            overview: "",
            seasonNumber: 4,
            episodeCount: 10,
            posterPath: nil,
            airDate: "2027-03-01"
        )

        XCTAssertEqual(
            UpcomingSeriesSelection.announcedSeasonToReactivate(
                in: [season],
                highestWatchedSeason: 3
            )?.seasonNumber,
            4
        )
    }

    func testDoesNotReactivateForPreviouslyWatchedSeasonOrMissingDate() {
        let oldSeason = TVSeason(
            id: 200,
            name: "Season 2",
            overview: "",
            seasonNumber: 2,
            episodeCount: 8,
            posterPath: nil,
            airDate: "2025-04-01"
        )
        let undatedSeason = TVSeason(
            id: 300,
            name: "Season 3",
            overview: "",
            seasonNumber: 3,
            episodeCount: 8,
            posterPath: nil,
            airDate: nil
        )

        XCTAssertNil(
            UpcomingSeriesSelection.announcedSeasonToReactivate(
                in: [oldSeason, undatedSeason],
                highestWatchedSeason: 2
            )
        )
    }

}
