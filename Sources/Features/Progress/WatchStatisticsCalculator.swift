import Foundation

/// Pure calculations for the annual viewing dashboard.
enum WatchStatisticsCalculator {
    static func uniqueMovieCount(_ movieIDs: [Int]) -> Int {
        Set(movieIDs).count
    }

    static func uniqueEpisodeCount(_ episodeIDs: [String]) -> Int {
        Set(episodeIDs).count
    }

    /// Counts viewing events beyond the first event for each distinct title/episode.
    static func additionalViewingCount(
        totalEvents: Int,
        uniqueEpisodes: Int,
        uniqueMovies: Int
    ) -> Int {
        max(totalEvents - uniqueEpisodes - uniqueMovies, 0)
    }

    /// Counts selected viewing events that are not the first recorded viewing
    /// of their identity across the complete history, including earlier years.
    static func additionalViewingCount<Event>(
        allEvents: [Event],
        selectedEvents: [Event],
        identity: (Event) -> String,
        watchedAt: (Event) -> Date,
        stableID: (Event) -> String
    ) -> Int {
        let firstEventIDs = Set(
            Dictionary(grouping: allEvents, by: identity).compactMap { _, values in
                values.min {
                    let lhsDate = watchedAt($0)
                    let rhsDate = watchedAt($1)
                    if lhsDate != rhsDate { return lhsDate < rhsDate }
                    return stableID($0) < stableID($1)
                }.map(stableID)
            }
        )
        return selectedEvents.filter { !firstEventIDs.contains(stableID($0)) }.count
    }

    /// Returns one count for each calendar month, January through December.
    static func monthlyCounts(
        episodeDates: [Date],
        movieDates: [Date],
        calendar: Calendar
    ) -> [Int] {
        var counts = Array(repeating: 0, count: 12)
        for date in episodeDates + movieDates {
            let month = calendar.component(.month, from: date)
            guard (1...12).contains(month) else { continue }
            counts[month - 1] += 1
        }
        return counts
    }

    /// Returns the zero-based month index with the most events; ties favor the earliest month.
    static func mostActiveMonthIndex(_ monthlyCounts: [Int]) -> Int? {
        guard let maximum = monthlyCounts.max(), maximum > 0 else { return nil }
        return monthlyCounts.firstIndex(of: maximum)
    }

    /// Average events per month with at least one registered viewing.
    static func averagePerActiveMonth(_ monthlyCounts: [Int]) -> Double {
        let activeMonths = monthlyCounts.filter { $0 > 0 }
        guard !activeMonths.isEmpty else { return 0 }
        return Double(activeMonths.reduce(0, +)) / Double(activeMonths.count)
    }
}
