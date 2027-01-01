import XCTest
@testable import WATCHLIST

final class WatchlistNotificationSyncPolicyTests: XCTestCase {
    private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

    func testImmediateNotificationPolicySuppressesPreviouslySentIDs() {
        let candidates: Set<String> = ["streaming-a", "season-b", "episode-c"]
        let sent: Set<String> = ["streaming-a", "episode-c"]

        XCTAssertEqual(
            WatchlistImmediateNotificationPolicy.alreadySentIDs(
                candidateIDs: candidates,
                sentIDs: sent
            ),
            ["streaming-a", "episode-c"]
        )
    }

    func testImmediateNotificationPolicyKeepsNewIDsEligible() {
        XCTAssertTrue(
            WatchlistImmediateNotificationPolicy.alreadySentIDs(
                candidateIDs: ["streaming-new", "season-new"],
                sentIDs: ["streaming-old"]
            ).isEmpty
        )
    }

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
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 62, existingManagedCount: 0),
            2
        )
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 64, existingManagedCount: 0),
            0
        )
    }

    func testManagedNotificationLimitNeverExceedsPreferredLimit() {
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 80, existingManagedCount: 80),
            60
        )
    }

    func testManagedNotificationLimitIgnoresNegativeUnmanagedCount() {
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 20, existingManagedCount: 25),
            60
        )
    }
    func testNotificationDateParserAcceptsValidDateOnlyValue() {
        XCTAssertNotNil(WatchlistNotificationDateParser.parse("2026-12-13"))
    }

    func testNotificationDateParserRejectsImpossibleCalendarDate() {
        XCTAssertNil(WatchlistNotificationDateParser.parse("2026-02-30"))
    }

    func testNotificationDateParserRejectsNonCanonicalDateFormat() {
        XCTAssertNil(WatchlistNotificationDateParser.parse("2026-2-3"))
    }

}
