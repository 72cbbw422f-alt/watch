import XCTest
@testable import WATCHLIST

final class PremiereCalendarDateTests: XCTestCase {
    func testParsesValidISODate() {
        let date = PremiereCalendarDate.parse("2026-12-08")
        XCTAssertNotNil(date)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        XCTAssertEqual(date.map { formatter.string(from: $0) }, "2026-12-08")
    }

    func testParsesLeapDay() {
        XCTAssertNotNil(PremiereCalendarDate.parse("2024-02-29"))
    }

    func testRejectsImpossibleCalendarDates() {
        XCTAssertNil(PremiereCalendarDate.parse("2026-02-30"))
        XCTAssertNil(PremiereCalendarDate.parse("2026-13-01"))
        XCTAssertNil(PremiereCalendarDate.parse("2026-04-31"))
    }

    func testRejectsNonISOAndEmptyValues() {
        XCTAssertNil(PremiereCalendarDate.parse("08/12/2026"))
        XCTAssertNil(PremiereCalendarDate.parse("2026/12/08"))
        XCTAssertNil(PremiereCalendarDate.parse(""))
    }
}
