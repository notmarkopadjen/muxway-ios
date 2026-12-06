import XCTest
@testable import MuxwayProtocol

/// The hub the Kotlin tests stand up over HTTP, as the calls it would see: the hub's client is
/// not ported yet, so what `Wheel.deliver` asks of it is recorded here, and answered as a hub would.
private final class Hub: Api {
    struct Call: Equatable {
        let address: String
        let button: String
        let x: Int
        let y: Int
        let count: Int
    }

    var seen: [Call] = []
    var answer: (Call) -> ApiError? = { _ in nil }

    func mouse(_ address: String, button: String, x: Int, y: Int, count: Int) throws {
        let call = Call(address: address, button: button, x: x, y: y, count: count)
        seen.append(call)
        if let refused = answer(call) { throw refused }
    }
}

final class WheelTests: XCTestCase {
    private let hub = Hub()

    private func drain(_ q: WheelQueue) -> [Int] {
        var out: [Int] = []
        while let n = q.next() { out.append(n.count) }
        return out
    }

    func testTheSameDirectionMergesAtTheLastCellAndTheOtherStartsAnEntry() throws {
        let q = WheelQueue()
        q.add(false, x: 3, y: 4, count: 3)
        q.add(false, x: 5, y: 6, count: 7)
        q.add(true, x: 7, y: 8)
        XCTAssertEqual(2, q.size)
        let down = try XCTUnwrap(q.next())
        XCTAssertEqual("wheeldown", down.button)
        XCTAssertEqual([5, 6, 10], [down.x, down.y, down.count])
        let up = try XCTUnwrap(q.next())
        XCTAssertEqual("wheelup", up.button)
        XCTAssertEqual([7, 8, 1], [up.x, up.y, up.count])
        XCTAssertNil(q.next())
    }

    func testAnEntryStopsAtTheCapAndAFewEntriesAreKept() {
        let q = WheelQueue()
        q.add(true, x: 1, y: 1, count: 45)
        q.add(true, x: 1, y: 1, count: 10)
        XCTAssertEqual(2, q.size)
        XCTAssertEqual(50, q.next()?.count)
        XCTAssertEqual(5, q.next()?.count)
        for i in 0..<6 { q.add(i % 2 == 0, x: 1, y: 1) }
        XCTAssertEqual(4, q.size)
        q.add(false, x: 1, y: 1, count: 200)
        XCTAssertEqual(4, q.size)
        XCTAssertEqual([1, 1, 1, 50], drain(q))
        q.add(true, x: 1, y: 1, count: 2)
        q.clear()
        XCTAssertEqual(0, q.size)
    }

    func testACountGoesInOneRequestWhereTheHubTakesIt() throws {
        XCTAssertTrue(try Wheel.deliver(hub, address: "h/w/0.0", n: Notches(up: false, x: 5, y: 3, count: 10), counted: true))
        XCTAssertEqual(1, hub.seen.count)
        XCTAssertEqual(Hub.Call(address: "h/w/0.0", button: "wheeldown", x: 5, y: 3, count: 10), hub.seen[0])
        XCTAssertTrue(try Wheel.deliver(hub, address: "h/w/0.0", n: Notches(up: true, x: 5, y: 3, count: 1), counted: true))
        XCTAssertEqual(Hub.Call(address: "h/w/0.0", button: "wheelup", x: 5, y: 3, count: 1), hub.seen[1])
    }

    func testAnOlderHubGetsTheNotchesOneByOneAndIsRemembered() throws {
        hub.answer = { $0.count > 1 ? ApiError(status: 400, code: "bad_input") : nil }
        XCTAssertFalse(try Wheel.deliver(hub, address: "h/w/0.0", n: Notches(up: false, x: 5, y: 3, count: 3), counted: true))
        XCTAssertEqual(4, hub.seen.count)
        XCTAssertEqual(3, hub.seen[0].count)
        for i in 1...3 { XCTAssertEqual(1, hub.seen[i].count) }
        XCTAssertFalse(try Wheel.deliver(hub, address: "h/w/0.0", n: Notches(up: false, x: 5, y: 3, count: 2), counted: false))
        XCTAssertEqual(6, hub.seen.count)
        XCTAssertEqual(1, hub.seen[4].count)
    }

    func testAPaneWithoutTheMouseRefusesTheSingleNotchTooAndThatGoesThrough() {
        hub.answer = { _ in ApiError(status: 400, code: "bad_input") }
        XCTAssertThrowsError(try Wheel.deliver(hub, address: "h/w/0.0", n: Notches(up: false, x: 5, y: 3, count: 3), counted: true)) {
            XCTAssertEqual("bad_input", ($0 as? ApiError)?.code)
        }
        XCTAssertEqual(2, hub.seen.count)
        hub.answer = { _ in ApiError(status: 400, code: "bad_json") }
        XCTAssertThrowsError(try Wheel.deliver(hub, address: "h/w/0.0", n: Notches(up: false, x: 5, y: 3, count: 3), counted: true)) {
            XCTAssertEqual("bad_json", ($0 as? ApiError)?.code)
        }
        XCTAssertEqual(3, hub.seen.count)
    }
}
