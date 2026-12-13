import XCTest
@testable import WATCHLIST

final class WatchlistNotificationDateParserTests: XCTestCase {
    func testParsesValidISODate() {
        XCTAssertNotNil(WatchlistNotificationDateParser.parse("2026-12-08"))
    }

    func testParsesLeapDay() {
        XCTAssertNotNil(WatchlistNotificationDateParser.parse("2024-02-29"))
    }

    func testRejectsImpossibleCalendarDates() {
        XCTAssertNil(WatchlistNotificationDateParser.parse("2026-02-30"))
        XCTAssertNil(WatchlistNotificationDateParser.parse("2026-04-31"))
        XCTAssertNil(WatchlistNotificationDateParser.parse("2026-13-01"))
    }

    func testRejectsNonISOAndIncompleteValues() {
        XCTAssertNil(WatchlistNotificationDateParser.parse("08/12/2026"))
        XCTAssertNil(WatchlistNotificationDateParser.parse("2026-2-8"))
        XCTAssertNil(WatchlistNotificationDateParser.parse(""))
    }
}
final class WatchlistNotificationPolicyTests: XCTestCase {
    func testManagedLimitReservesSlotsForUnmanagedReminders() {
        XCTAssertEqual(WatchlistNotificationCapacity.managedLimit(existingRequestCount: 0, existingManagedCount: 0), 60)
        XCTAssertEqual(WatchlistNotificationCapacity.managedLimit(existingRequestCount: 62, existingManagedCount: 60), 2)
        XCTAssertEqual(WatchlistNotificationCapacity.managedLimit(existingRequestCount: 64, existingManagedCount: 60), 0)
    }

    func testManagedLimitNeverExceedsPreferredLimitOrGoesBelowZero() {
        XCTAssertEqual(WatchlistNotificationCapacity.managedLimit(existingRequestCount: 80, existingManagedCount: 0), 60)
        XCTAssertEqual(WatchlistNotificationCapacity.managedLimit(existingRequestCount: 20, existingManagedCount: 25), 60)
    }

    func testSyncPolicyAllowsFirstSyncAndForcedSync() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(WatchlistNotificationSyncPolicy.shouldSynchronize(lastSync: nil, now: now))
        XCTAssertTrue(WatchlistNotificationSyncPolicy.shouldSynchronize(
            lastSync: now, now: now, force: true
        ))
    }

    func testSyncPolicyWaitsUntilMinimumIntervalHasElapsed() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let justBefore = now.addingTimeInterval(-WatchlistNotificationSyncPolicy.minimumInterval + 1)
        let exactlyAt = now.addingTimeInterval(-WatchlistNotificationSyncPolicy.minimumInterval)
        XCTAssertFalse(WatchlistNotificationSyncPolicy.shouldSynchronize(lastSync: justBefore, now: now))
        XCTAssertTrue(WatchlistNotificationSyncPolicy.shouldSynchronize(lastSync: exactlyAt, now: now))
    }

    func testSuccessfulSyncUsesCurrentTimestamp() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(
            WatchlistNotificationSyncPolicy.completionTimestamp(now: now, hadTransientFailure: false),
            now
        )
    }

    func testTransientFailureSchedulesRetryAfterRetryInterval() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let timestamp = WatchlistNotificationSyncPolicy.completionTimestamp(
            now: now, hadTransientFailure: true
        )
        XCTAssertEqual(
            now.timeIntervalSince(timestamp),
            WatchlistNotificationSyncPolicy.minimumInterval - WatchlistNotificationSyncPolicy.retryInterval,
            accuracy: 0.001
        )
        XCTAssertTrue(WatchlistNotificationSyncPolicy.shouldSynchronize(
            lastSync: timestamp,
            now: now.addingTimeInterval(WatchlistNotificationSyncPolicy.retryInterval)
        ))
    }
}
