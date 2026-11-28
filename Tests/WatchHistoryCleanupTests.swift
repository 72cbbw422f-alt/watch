import XCTest
@testable import WATCHLIST

final class WatchHistoryCleanupTests: XCTestCase {
    private struct Viewing {
        let id: String
        let date: Date
    }

    func testKeepsEarliestViewingAndReturnsOnlyAdditionalEvents() {
        let first = Viewing(id: "a", date: Date(timeIntervalSince1970: 100))
        let second = Viewing(id: "b", date: Date(timeIntervalSince1970: 300))
        let middle = Viewing(id: "c", date: Date(timeIntervalSince1970: 200))

        let extras = WatchHistoryCleanup.additionalEventsToDelete(
            from: [second, first, middle],
            watchedAt: { $0.date },
            identity: { $0.id }
        )

        XCTAssertEqual(extras.map(\.id), ["c", "b"])
    }

    func testEqualTimestampsUseStableIdentityToChooseRetainedViewing() {
        let laterIdentity = Viewing(id: "b", date: Date(timeIntervalSince1970: 100))
        let earlierIdentity = Viewing(id: "a", date: Date(timeIntervalSince1970: 100))

        let extras = WatchHistoryCleanup.additionalEventsToDelete(
            from: [laterIdentity, earlierIdentity],
            watchedAt: { $0.date },
            identity: { $0.id }
        )

        XCTAssertEqual(extras.map(\.id), ["b"])
    }

    func testSingleViewingHasNoAdditionalEventsToDelete() {
        let only = Viewing(id: "only", date: Date(timeIntervalSince1970: 100))

        let extras = WatchHistoryCleanup.additionalEventsToDelete(
            from: [only],
            watchedAt: { $0.date },
            identity: { $0.id }
        )

        XCTAssertTrue(extras.isEmpty)
    }

    func testEmptyViewingListHasNoAdditionalEventsToDelete() {
        let extras = WatchHistoryCleanup.additionalEventsToDelete(
            from: [Viewing](),
            watchedAt: { $0.date },
            identity: { $0.id }
        )

        XCTAssertTrue(extras.isEmpty)
    }
}
