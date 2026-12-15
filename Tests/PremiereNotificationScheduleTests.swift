import XCTest
@testable import WATCHLIST

final class PremiereNotificationScheduleTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        hour: Int = 12,
        minute: Int = 0
    ) -> Date {
        calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute
        ))!
    }

    func testSameDayReminderUsesCalendarDateWithoutFixedHour() throws {
        let scheduled = try PremiereNotificationSchedule.scheduledDate(
            premiereDate: date(2026, 12, 20),
            leadDays: 0,
            now: date(2026, 12, 1),
            calendar: calendar
        )

        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: scheduled)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 12)
        XCTAssertEqual(components.day, 20)
        XCTAssertEqual(components.hour, 0)
        XCTAssertEqual(components.minute, 0)
    }

    func testSameDayReminderIsRejectedAfterDeliveryDayHasStarted() {
        XCTAssertThrowsError(try PremiereNotificationSchedule.scheduledDate(
            premiereDate: date(2026, 12, 20),
            leadDays: 0,
            now: date(2026, 12, 20, hour: 0, minute: 1),
            calendar: calendar
        )) { error in
            guard let error = error as? PremiereNotificationError else {
                return XCTFail("Unexpected error: \\(error)")
            }
            if case .reminderTooLate = error { } else {
                XCTFail("Expected reminderTooLate, got \\(error)")
            }
        }
    }

    func testSameDayReminderRemainsAvailableBeforeDeliveryDay() throws {
        let scheduled = try PremiereNotificationSchedule.scheduledDate(
            premiereDate: date(2026, 12, 21),
            leadDays: 0,
            now: date(2026, 12, 20, hour: 23, minute: 59),
            calendar: calendar
        )
        XCTAssertEqual(calendar.startOfDay(for: scheduled), date(2026, 12, 21, hour: 0))
    }

    func testOneDayReminderUsesPreviousCalendarDay() throws {
        let scheduled = try PremiereNotificationSchedule.scheduledDate(
            premiereDate: date(2026, 12, 20),
            leadDays: 1,
            now: date(2026, 12, 1),
            calendar: calendar
        )

        let components = calendar.dateComponents([.day, .hour], from: scheduled)
        XCTAssertEqual(components.day, 19)
        XCTAssertEqual(components.hour, 0)
    }

    func testSevenDayReminderUsesPreviousCalendarWeek() throws {
        let scheduled = try PremiereNotificationSchedule.scheduledDate(
            premiereDate: date(2026, 12, 20),
            leadDays: 7,
            now: date(2026, 12, 1),
            calendar: calendar
        )

        let components = calendar.dateComponents([.day, .hour], from: scheduled)
        XCTAssertEqual(components.day, 13)
        XCTAssertEqual(components.hour, 0)
    }

    func testPastReminderDateIsRejected() {
        XCTAssertThrowsError(try PremiereNotificationSchedule.scheduledDate(
            premiereDate: date(2026, 12, 2),
            leadDays: 1,
            now: date(2026, 12, 1, hour: 10),
            calendar: calendar
        )) { error in
            guard let error = error as? PremiereNotificationError else { return XCTFail("Unexpected error: \\(error)") }
            if case .reminderTooLate = error { } else { XCTFail("Expected reminderTooLate, got \\(error)") }
        }
    }

    func testUnsupportedLeadTimeIsRejected() {
        XCTAssertThrowsError(try PremiereNotificationSchedule.scheduledDate(
            premiereDate: date(2026, 12, 20),
            leadDays: 3,
            now: date(2026, 12, 1),
            calendar: calendar
        )) { error in
            guard let error = error as? PremiereNotificationError else { return XCTFail("Unexpected error: \\(error)") }
            if case .invalidLeadDays = error { } else { XCTFail("Expected invalidLeadDays, got \\(error)") }
        }
    }

    func testSevenDayReminderUsesLocalCalendarDateAcrossDaylightSavingChange() throws {
        var stockholm = Calendar(identifier: .gregorian)
        stockholm.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let premiereDate = stockholm.date(from: DateComponents(
            year: 2027, month: 4, day: 5, hour: 12
        ))!
        let now = stockholm.date(from: DateComponents(
            year: 2027, month: 3, day: 1, hour: 12
        ))!

        let scheduled = try PremiereNotificationSchedule.scheduledDate(
            premiereDate: premiereDate,
            leadDays: 7,
            now: now,
            calendar: stockholm
        )

        let components = stockholm.dateComponents([.year, .month, .day, .hour], from: scheduled)
        XCTAssertEqual(components.year, 2027)
        XCTAssertEqual(components.month, 3)
        XCTAssertEqual(components.day, 29)
        XCTAssertEqual(components.hour, 0)
        XCTAssertEqual(stockholm.timeZone.secondsFromGMT(for: scheduled), 7_200)
    }

    func testNotificationCapacityReservesSlotsForManualReminders() {
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 12, existingManagedCount: 8),
            60
        )
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 50, existingManagedCount: 10),
            24
        )
    }

    func testNotificationCapacityNeverExceedsSystemLimit() {
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 64, existingManagedCount: 20),
            20
        )
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 70, existingManagedCount: 0),
            0
        )
    }

    func testNotificationCapacityRetainsPreferredManagedLimitWhenSpaceAllows() {
        XCTAssertEqual(
            WatchlistNotificationCapacity.managedLimit(existingRequestCount: 4, existingManagedCount: 4),
            60
        )
    }
}
