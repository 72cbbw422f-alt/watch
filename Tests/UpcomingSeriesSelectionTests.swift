import XCTest
@testable import WATCHLIST

final class UpcomingSeriesSelectionTests: XCTestCase {
    func testRecentlyWatchedSeriesMovesAheadOfOlderProgress() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(
            ProgressQueueOrdering.shouldPrecede(
                firstWatchedAt: now,
                firstLibraryUpdatedAt: now.addingTimeInterval(-100_000),
                secondWatchedAt: now.addingTimeInterval(-3_600),
                secondLibraryUpdatedAt: now
            )
        )
    }

    func testSeriesWithViewingHistoryPrecedesSeriesWithoutIt() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(
            ProgressQueueOrdering.shouldPrecede(
                firstWatchedAt: now,
                firstLibraryUpdatedAt: now.addingTimeInterval(-100_000),
                secondWatchedAt: nil,
                secondLibraryUpdatedAt: now
            )
        )
        XCTAssertFalse(
            ProgressQueueOrdering.shouldPrecede(
                firstWatchedAt: nil,
                firstLibraryUpdatedAt: now,
                secondWatchedAt: now.addingTimeInterval(-1),
                secondLibraryUpdatedAt: now.addingTimeInterval(-100_000)
            )
        )
    }

    func testUnwatchedSeriesKeepLibraryRecencyAsFallback() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(
            ProgressQueueOrdering.shouldPrecede(
                firstWatchedAt: nil,
                firstLibraryUpdatedAt: now,
                secondWatchedAt: nil,
                secondLibraryUpdatedAt: now.addingTimeInterval(-1)
            )
        )
    }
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

    func testTodayISODateUsesSuppliedLocalCalendarAndTimezone() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let instant = ISO8601DateFormatter().date(from: "2026-12-15T01:00:00Z")!

        XCTAssertEqual(
            UpcomingDateFormatting.todayISODate(for: instant, calendar: calendar),
            "2026-12-14"
        )
    }

    func testTodayISODateRespectsPositiveTimezoneAcrossUTCDateBoundary() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Pacific/Kiritimati")!
        let instant = ISO8601DateFormatter().date(from: "2026-12-14T12:30:00Z")!

        XCTAssertEqual(
            UpcomingDateFormatting.todayISODate(for: instant, calendar: calendar),
            "2026-12-15"
        )
    }

    func testFormatsDateInEnglishWithoutChangingCalendarDay() {
        XCTAssertEqual(
            UpcomingDateFormatting.displayDate(from: "2026-12-08"),
            "Tuesday 8 December"
        )
    }

    func testFormatsLeapDay() {
        XCTAssertEqual(
            UpcomingDateFormatting.displayDate(from: "2024-02-29"),
            "Thursday 29 February"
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

    func testAnnouncedSeasonWithoutEpisodeCountIsStillDetected() {
        let season = TVSeason(
            id: 500,
            name: "Season 5",
            overview: "",
            seasonNumber: 5,
            episodeCount: 0,
            posterPath: nil,
            airDate: "2027-06-01"
        )

        XCTAssertEqual(
            UpcomingSeriesSelection.announcedSeasonToReactivate(
                in: [season],
                highestWatchedSeason: 4
            )?.seasonNumber,
            5
        )
    }

    func testReturnWatchMovesToMonitoringBeforePremiere() {
        let season = TVSeason(
            id: 600,
            name: "Season 6",
            overview: "",
            seasonNumber: 6,
            episodeCount: 8,
            posterPath: nil,
            airDate: "2027-06-01"
        )

        XCTAssertEqual(
            UpcomingSeriesSelection.reactivatedStatus(for: season, todayISODate: "2027-01-01"),
            .monitoring
        )
    }

    func testReturnWatchMovesToWatchingAfterEpisodesAreAvailable() {
        let season = TVSeason(
            id: 700,
            name: "Season 7",
            overview: "",
            seasonNumber: 7,
            episodeCount: 8,
            posterPath: nil,
            airDate: "2026-11-20"
        )

        XCTAssertEqual(
            UpcomingSeriesSelection.reactivatedStatus(for: season, todayISODate: "2026-12-10"),
            .watching
        )
    }

    func testAnnouncedSeasonWithoutEpisodesDoesNotBecomeWatchingAfterDate() {
        let season = TVSeason(
            id: 800,
            name: "Season 8",
            overview: "",
            seasonNumber: 8,
            episodeCount: 0,
            posterPath: nil,
            airDate: "2026-11-20"
        )

        XCTAssertEqual(
            UpcomingSeriesSelection.reactivatedStatus(for: season, todayISODate: "2026-12-10"),
            .monitoring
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

    func testFastISODateValidationHandlesLeapYearsAndMonthLengths() {
        for valid in ["0001-01-01", "2024-02-29", "2000-02-29", "2026-04-30", "9999-12-31"] {
            XCTAssertTrue(UpcomingDateFormatting.isValidISODate(valid), "Expected valid date: \\(valid)")
        }

        for invalid in ["0000-01-01", "2023-02-29", "1900-02-29", "2026-04-31", "2026-13-01", "2026-00-10", "2026-01-00", "2026-1-01", "2026/01/01", "abcd-01-01"] {
            XCTAssertFalse(UpcomingDateFormatting.isValidISODate(invalid), "Expected invalid date: \\(invalid)")
        }
    }

}
