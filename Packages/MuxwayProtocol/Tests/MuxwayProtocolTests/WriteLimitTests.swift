import XCTest
@testable import MuxwayProtocol

/// One write a second, ten a minute: the watch's limit and the voice answer's.
final class WriteLimitTests: XCTestCase {
    private let t0: Int64 = 1_767_225_600_000

    func testASecondWriteInsideTheSameSecondIsRefused() {
        var limit = WriteLimit()
        XCTAssertTrue(limit.take(t0))
        XCTAssertFalse(limit.take(t0 + 999))
        XCTAssertTrue(limit.take(t0 + 1_000))
    }

    func testTheEleventhWriteOfAMinuteIsRefusedAndTheWindowMoves() {
        var limit = WriteLimit()
        for i in 0..<10 { XCTAssertTrue(limit.take(t0 + Int64(i) * 2_000), "write \(i + 1)") }
        XCTAssertFalse(limit.take(t0 + 30_000))
        XCTAssertFalse(limit.take(t0 + 59_999))
        // The first write is a minute old: one may go, and only one.
        XCTAssertTrue(limit.take(t0 + 60_000))
        XCTAssertFalse(limit.take(t0 + 61_500))
        XCTAssertTrue(limit.take(t0 + 62_000))
    }

    func testARefusedWriteIsNotCounted() {
        var limit = WriteLimit()
        XCTAssertTrue(limit.take(t0))
        for i in 1...50 { XCTAssertFalse(limit.take(t0 + Int64(i))) }
        XCTAssertTrue(limit.take(t0 + 1_000))
    }

    func testAClockThatWentBackOrWrapsNeitherTrapsNorOpensTheLimit() {
        var limit = WriteLimit()
        XCTAssertTrue(limit.take(t0))
        XCTAssertFalse(limit.take(t0 - 5_000))
        XCTAssertFalse(limit.take(Int64.min))
        var edge = WriteLimit()
        XCTAssertTrue(edge.take(Int64.max))
        XCTAssertFalse(edge.take(Int64.min))
    }
}
