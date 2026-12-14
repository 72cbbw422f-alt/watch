import XCTest
@testable import WATCHLIST

final class WatchStatisticsCalculatorTests: XCTestCase {
    func testUniqueCountsIgnoreRepeatedViewingEvents() {
        XCTAssertEqual(
            WatchStatisticsCalculator.uniqueMovieCount([550, 550, 680, 550]),
            2
        )
        XCTAssertEqual(
            WatchStatisticsCalculator.uniqueEpisodeCount([
                "tv-1396-s1-e1",
                "tv-1396-s1-e1",
                "tv-1396-s1-e2"
            ]),
            2
        )
    }

    func testAdditionalViewingCountCountsOnlyEventsBeyondFirstView() {
        XCTAssertEqual(
            WatchStatisticsCalculator.additionalViewingCount(
                totalEvents: 8,
                uniqueEpisodes: 4,
                uniqueMovies: 2
            ),
            2
        )
    }

    func testAdditionalViewingCountNeverReturnsNegativeValue() {
        XCTAssertEqual(
            WatchStatisticsCalculator.additionalViewingCount(
                totalEvents: 2,
                uniqueEpisodes: 3,
                uniqueMovies: 1
            ),
            0
        )
    }

    private struct Viewing {
        let id: String
        let identity: String
        let date: Date
    }

    func testRewatchInSelectedYearCountsWhenFirstViewingWasInEarlierYear() {
        let first = Viewing(id: "first", identity: "movie-550", date: date("2025-06-01T10:00:00Z"))
        let rewatch = Viewing(id: "rewatch", identity: "movie-550", date: date("2026-02-01T10:00:00Z"))

        XCTAssertEqual(
            WatchStatisticsCalculator.additionalViewingCount(
                allEvents: [first, rewatch],
                selectedEvents: [rewatch],
                identity: { $0.identity },
                watchedAt: { $0.date },
                stableID: { $0.id }
            ),
            1
        )
    }

    func testFirstViewingInSelectedYearIsNotCountedAsRewatch() {
        let first = Viewing(id: "first", identity: "episode-1", date: date("2026-02-01T10:00:00Z"))

        XCTAssertEqual(
            WatchStatisticsCalculator.additionalViewingCount(
                allEvents: [first],
                selectedEvents: [first],
                identity: { $0.identity },
                watchedAt: { $0.date },
                stableID: { $0.id }
            ),
            0
        )
    }

    func testSameTimestampUsesStableIDToChooseFirstViewing() {
        let first = Viewing(id: "a", identity: "episode-1", date: date("2026-01-01T10:00:00Z"))
        let second = Viewing(id: "b", identity: "episode-1", date: date("2026-01-01T10:00:00Z"))

        XCTAssertEqual(
            WatchStatisticsCalculator.additionalViewingCount(
                allEvents: [second, first],
                selectedEvents: [first, second],
                identity: { $0.identity },
                watchedAt: { $0.date },
                stableID: { $0.id }
            ),
            1
        )
    }

    func testSameTimestampRewatchResultDoesNotDependOnFetchOrder() {
        let first = Viewing(id: "a", identity: "episode-1", date: date("2026-01-01T10:00:00Z"))
        let second = Viewing(id: "b", identity: "episode-1", date: date("2026-01-01T10:00:00Z"))
        let expected = 1

        for events in [[first, second], [second, first]] {
            XCTAssertEqual(
                WatchStatisticsCalculator.additionalViewingCount(
                    allEvents: events,
                    selectedEvents: events,
                    identity: { $0.identity },
                    watchedAt: { $0.date },
                    stableID: { $0.id }
                ),
                expected
            )
        }
    }

    func testOnlyEventsAfterEarliestViewingAreCountedAsRewatches() {
        let first = Viewing(id: "a", identity: "episode-1", date: date("2025-01-01T10:00:00Z"))
        let second = Viewing(id: "b", identity: "episode-1", date: date("2026-01-01T10:00:00Z"))
        let third = Viewing(id: "c", identity: "episode-1", date: date("2026-02-01T10:00:00Z"))
        let unrelated = Viewing(id: "d", identity: "episode-2", date: date("2026-03-01T10:00:00Z"))

        XCTAssertEqual(
            WatchStatisticsCalculator.additionalViewingCount(
                allEvents: [first, second, third, unrelated],
                selectedEvents: [second, third, unrelated],
                identity: { $0.identity },
                watchedAt: { $0.date },
                stableID: { $0.id }
            ),
            2
        )
    }

    func testMonthlyCountsCombineFilmAndEpisodeEvents() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let dates = [
            date("2026-01-02T10:00:00Z"),
            date("2026-01-18T10:00:00Z"),
            date("2026-03-01T10:00:00Z")
        ]
        let movieDates = [
            date("2026-01-25T10:00:00Z"),
            date("2026-12-31T10:00:00Z")
        ]

        let counts = WatchStatisticsCalculator.monthlyCounts(
            episodeDates: dates,
            movieDates: movieDates,
            calendar: calendar
        )

        XCTAssertEqual(counts.count, 12)
        XCTAssertEqual(counts[0], 3)
        XCTAssertEqual(counts[2], 1)
        XCTAssertEqual(counts[11], 1)
        XCTAssertEqual(counts.reduce(0, +), 5)
    }

    func testMostActiveMonthUsesFirstMonthWhenThereIsATie() {
        XCTAssertEqual(
            WatchStatisticsCalculator.mostActiveMonthIndex([0, 3, 1, 3]),
            1
        )
    }

    func testMostActiveMonthIsNilWhenThereAreNoEvents() {
        XCTAssertNil(WatchStatisticsCalculator.mostActiveMonthIndex([0, 0, 0]))
    }

    func testAveragePerActiveMonthIgnoresMonthsWithoutEvents() {
        XCTAssertEqual(
            WatchStatisticsCalculator.averagePerActiveMonth([4, 0, 2, 0, 6]),
            4.0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            WatchStatisticsCalculator.averagePerActiveMonth([0, 0, 0]),
            0
        )
    }

    func testCountsByIdentityCountsRepeatedEventsWithoutLosingDistinctTitles() {
        let events = [
            Viewing(id: "a", identity: "episode-1", date: date("2026-01-01T10:00:00Z")),
            Viewing(id: "b", identity: "episode-1", date: date("2026-01-02T10:00:00Z")),
            Viewing(id: "c", identity: "episode-2", date: date("2026-01-03T10:00:00Z"))
        ]

        XCTAssertEqual(
            WatchStatisticsCalculator.countsByIdentity(events: events, identity: { $0.identity }),
            ["episode-1": 2, "episode-2": 1]
        )
    }

    func testCountsByIdentityReturnsEmptyDictionaryForEmptyHistory() {
        let events: [Viewing] = []
        XCTAssertTrue(
            WatchStatisticsCalculator.countsByIdentity(events: events, identity: { $0.identity }).isEmpty
        )
    }

    func testEventBasedUniqueCountsAvoidChangingDistinctIdentitySemantics() {
        let events = [
            Viewing(id: "a", identity: "episode-1", date: date("2026-01-01T10:00:00Z")),
            Viewing(id: "b", identity: "episode-1", date: date("2026-01-02T10:00:00Z")),
            Viewing(id: "c", identity: "episode-2", date: date("2026-01-03T10:00:00Z"))
        ]
        XCTAssertEqual(
            WatchStatisticsCalculator.uniqueEpisodeCount(events: events, identity: { $0.identity }),
            2
        )
        XCTAssertEqual(
            WatchStatisticsCalculator.uniqueMovieCount(events: [550, 550, 680], identity: { $0 }),
            2
        )
    }

    func testEventBasedMonthlyCountsMatchDateBasedCounts() {
        let episodes = [
            Viewing(id: "a", identity: "episode-1", date: date("2026-01-02T10:00:00Z")),
            Viewing(id: "b", identity: "episode-2", date: date("2026-03-01T10:00:00Z"))
        ]
        let movies = [
            Viewing(id: "c", identity: "movie-550", date: date("2026-01-25T10:00:00Z")),
            Viewing(id: "d", identity: "movie-680", date: date("2026-12-31T10:00:00Z"))
        ]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let eventCounts = WatchStatisticsCalculator.monthlyCounts(
            episodeEvents: episodes,
            movieEvents: movies,
            watchedAt: { $0.date },
            movieWatchedAt: { $0.date },
            calendar: calendar
        )
        let dateCounts = WatchStatisticsCalculator.monthlyCounts(
            episodeDates: episodes.map(\\.date),
            movieDates: movies.map(\\.date),
            calendar: calendar
        )
        XCTAssertEqual(eventCounts, dateCounts)
    }

    private func date(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }
}
