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

    func testUpcomingDateComparisonHandlesYearBoundary() {
        XCTAssertTrue(UpcomingDateFormatting.isOnOrAfter("2027-01-01", today: "2026-12-31"))
        XCTAssertFalse(UpcomingDateFormatting.isOnOrAfter("2026-12-30", today: "2026-12-31"))
    }
}
