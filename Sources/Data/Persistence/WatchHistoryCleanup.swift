import Foundation

/// Selects all viewing events except the earliest registered event.
/// A stable identity tie-breaker makes the retained event deterministic when timestamps match.
enum WatchHistoryCleanup {
    static func additionalEventsToDelete<Event>(
        from events: [Event],
        watchedAt: (Event) -> Date,
        identity: (Event) -> String
    ) -> [Event] {
        let ordered = events.sorted {
            let lhsDate = watchedAt($0)
            let rhsDate = watchedAt($1)
            if lhsDate != rhsDate { return lhsDate < rhsDate }
            return identity($0) < identity($1)
        }
        return Array(ordered.dropFirst())
    }
}
