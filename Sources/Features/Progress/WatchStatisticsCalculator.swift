import Foundation

/// Pure calculations for the annual viewing dashboard.
enum WatchStatisticsCalculator {
    static func uniqueMovieCount(_ movieIDs: [Int]) -> Int {
        Set(movieIDs).count
    }

    static func uniqueEpisodeCount(_ episodeIDs: [String]) -> Int {
        Set(episodeIDs).count
    }

    /// Counts distinct episode identities directly from events, avoiding an
    /// intermediate array of identity strings for large annual histories.
    static func uniqueEpisodeCount<Event>(
        events: [Event],
        identity: (Event) -> String
    ) -> Int {
        var identities = Set<String>()
        identities.reserveCapacity(min(events.count, 512))
        for event in events {
            identities.insert(identity(event))
        }
        return identities.count
    }

    /// Counts distinct movie IDs directly from events without mapping an
    /// intermediate array of IDs.
    static func uniqueMovieCount<Event>(
        events: [Event],
        identity: (Event) -> Int
    ) -> Int {
        var identities = Set<Int>()
        identities.reserveCapacity(min(events.count, 512))
        for event in events {
            identities.insert(identity(event))
        }
        return identities.count
    }

    /// Builds compact identity counts without allocating grouped event arrays.
    static func countsByIdentity<Event, Key: Hashable>(
        events: [Event],
        identity: (Event) -> Key
    ) -> [Key: Int] {
        var counts: [Key: Int] = [:]
        counts.reserveCapacity(min(events.count, 512))
        for event in events {
            counts[identity(event), default: 0] += 1
        }
        return counts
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
        // Keep only the earliest event identity per episode/movie. A single
        // pass avoids Dictionary(grouping:), which temporarily allocates an
        // array for every identity and duplicates references across the history.
        var firstEvents: [String: (date: Date, id: String)] = [:]
        firstEvents.reserveCapacity(min(allEvents.count, 512))

        for event in allEvents {
            let key = identity(event)
            let date = watchedAt(event)
            let id = stableID(event)

            if let current = firstEvents[key] {
                if date < current.date || (date == current.date && id < current.id) {
                    firstEvents[key] = (date, id)
                }
            } else {
                firstEvents[key] = (date, id)
            }
        }

        return selectedEvents.reduce(into: 0) { count, event in
            let key = identity(event)
            guard firstEvents[key]?.id != stableID(event) else { return }
            count += 1
        }
    }

    /// Returns one count for each calendar month, January through December.
    static func monthlyCounts(
        episodeDates: [Date],
        movieDates: [Date],
        calendar: Calendar
    ) -> [Int] {
        var counts = Array(repeating: 0, count: 12)

        // Iterate the two collections separately to avoid allocating a
        // concatenated date array for large viewing histories.
        for date in episodeDates {
            let month = calendar.component(.month, from: date)
            guard (1...12).contains(month) else { continue }
            counts[month - 1] += 1
        }
        for date in movieDates {
            let month = calendar.component(.month, from: date)
            guard (1...12).contains(month) else { continue }
            counts[month - 1] += 1
        }
        return counts
    }

    /// Counts months directly from event collections without allocating
    /// separate arrays of dates for the annual dashboard.
    static func monthlyCounts<Episode, Movie>(
        episodeEvents: [Episode],
        movieEvents: [Movie],
        watchedAt: (Episode) -> Date,
        movieWatchedAt: (Movie) -> Date,
        calendar: Calendar
    ) -> [Int] {
        var counts = Array(repeating: 0, count: 12)
        for event in episodeEvents {
            let month = calendar.component(.month, from: watchedAt(event))
            if (1...12).contains(month) { counts[month - 1] += 1 }
        }
        for event in movieEvents {
            let month = calendar.component(.month, from: movieWatchedAt(event))
            if (1...12).contains(month) { counts[month - 1] += 1 }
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
        var total = 0
        var activeMonthCount = 0
        for count in monthlyCounts where count > 0 {
            total += count
            activeMonthCount += 1
        }
        guard activeMonthCount > 0 else { return 0 }
        return Double(total) / Double(activeMonthCount)
    }
}
