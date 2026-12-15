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
