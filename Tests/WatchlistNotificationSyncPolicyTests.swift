import XCTest
@testable import WATCHLIST

final class WatchlistNotificationSyncPolicyTests: XCTestCase {
    private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

    func testMissingPreviousSyncAllowsInitialSynchronization() {
        XCTAssertTrue(
            WatchlistNotificationSyncPolicy.shouldSynchronize(
                lastSync: nil,
                now: referenceDate
            )
        )
    }

    func testSynchronizationIsThrottledBeforeSixHours() {
        let lastSync = referenceDate
        let now = lastSync.addingTimeInterval(6 * 60 * 60 - 1)

        XCTAssertFalse(
            WatchlistNotificationSyncPolicy.shouldSynchronize(
                lastSync: lastSync,
                now: now
            )
        )
    }

    func testSynchronizationIsAllowedAtSixHourBoundary() {
        let lastSync = referenceDate
        let now = lastSync.addingTimeInterval(6 * 60 * 60)

        XCTAssertTrue(
            WatchlistNotificationSyncPolicy.shouldSynchronize(
                lastSync: lastSync,
                now: now
            )
        )
    }

    func testForcedSynchronizationBypassesThrottle() {
        XCTAssertTrue(
            WatchlistNotificationSyncPolicy.shouldSynchronize(
                lastSync: referenceDate,
                now: referenceDate.addingTimeInterval(60),
                force: true
            )
        )
    }

    func testSuccessfulSyncUsesCurrentTimeAsCompletionTimestamp() {
        XCTAssertEqual(
            WatchlistNotificationSyncPolicy.completionTimestamp(
                now: referenceDate,
                hadTransientFailure: false
            ),
            referenceDate
        )
    }

    func testTransientFailureSchedulesRetryAfterThirtyMinutes() {
        let timestamp = WatchlistNotificationSyncPolicy.completionTimestamp(
            now: referenceDate,
            hadTransientFailure: true
        )
        XCTAssertEqual(
            timestamp.addingTimeInterval(WatchlistNotificationSyncPolicy.minimumInterval),
            referenceDate.addingTimeInterval(WatchlistNotificationSyncPolicy.retryInterval)
        )
    }

    func testManagedNotificationLimitReservesCapacityForManualReminders() {
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 0, existingManagedCount: 0),
            60
        )
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 62, existingManagedCount: 60),
            2
        )
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 64, existingManagedCount: 60),
            0
        )
    }

    func testManagedNotificationLimitNeverExceedsPreferredLimit() {
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 80, existingManagedCount: 0),
            60
        )
    }

    func testManagedNotificationLimitIgnoresNegativeUnmanagedCount() {
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 20, existingManagedCount: 25),
            60
        )
    }
}
