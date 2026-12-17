import XCTest
@testable import WATCHLIST

final class SeasonRefreshBatchingTests: XCTestCase {
    func testEmptyInputProducesNoBatches() {
        XCTAssertTrue(SeasonRefreshBatching.batches(of: [Int](), maximumCount: 4).isEmpty)
    }

    func testNonPositiveMaximumCountProducesNoBatches() {
        XCTAssertTrue(SeasonRefreshBatching.batches(of: [1, 2, 3], maximumCount: 0).isEmpty)
        XCTAssertTrue(SeasonRefreshBatching.batches(of: [1, 2, 3], maximumCount: -2).isEmpty)
    }

    func testInputSmallerThanLimitRemainsOneBatch() {
        XCTAssertEqual(
            SeasonRefreshBatching.batches(of: [1, 2, 3], maximumCount: 4),
            [[1, 2, 3]]
        )
    }

    func testExactMultipleProducesFullBatches() {
        XCTAssertEqual(
            SeasonRefreshBatching.batches(of: Array(1...8), maximumCount: 4),
            [[1, 2, 3, 4], [5, 6, 7, 8]]
        )
    }

    func testRemainderProducesSmallerFinalBatchWithoutDroppingOrReordering() {
        let input = Array(1...10)
        let batches = SeasonRefreshBatching.batches(of: input, maximumCount: 4)

        XCTAssertEqual(batches, [[1, 2, 3, 4], [5, 6, 7, 8], [9, 10]])
        XCTAssertTrue(batches.allSatisfy { $0.count <= 4 })
        XCTAssertEqual(batches.flatMap { $0 }, input)
    }

    func testSingleItemLimitPreservesEveryElement() {
        let input = [7, 3, 9]
        XCTAssertEqual(
            SeasonRefreshBatching.batches(of: input, maximumCount: 1),
            [[7], [3], [9]]
        )
    }
}
