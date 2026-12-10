import XCTest
@testable import MuxwayProtocol

/// The hub the Kotlin tests stand up over HTTP, as the calls it would see: what `Wheel.deliver`
/// asks of a hub's client is recorded here, and answered as a hub would.
private final class Mice: MouseSender {
    struct Call: Equatable {
        let address: String
        let button: String
        let x: Int
        let y: Int
        let count: Int
    }

    var seen: [Call] = []
    var answer: (Call) -> ApiError? = { _ in nil }

    func mouse(_ address: String, button: String, x: Int, y: Int, count: Int, client: String?) async throws {
        XCTAssertNil(client)
        let call = Call(address: address, button: button, x: x, y: y, count: count)
        seen.append(call)
        if let refused = answer(call) { throw refused }
    }
}

final class WheelTests: XCTestCase {
    private let hub = Mice()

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

    func testACountGoesInOneRequestWhereTheHubTakesIt() async throws {
        let counted = try await Wheel.deliver(hub, address: "h/w/0.0", n: Notches(up: false, x: 5, y: 3, count: 10), counted: true)
        XCTAssertTrue(counted)
        XCTAssertEqual(1, hub.seen.count)
        XCTAssertEqual(Mice.Call(address: "h/w/0.0", button: "wheeldown", x: 5, y: 3, count: 10), hub.seen[0])
        let single = try await Wheel.deliver(hub, address: "h/w/0.0", n: Notches(up: true, x: 5, y: 3, count: 1), counted: true)
        XCTAssertTrue(single)
        XCTAssertEqual(Mice.Call(address: "h/w/0.0", button: "wheelup", x: 5, y: 3, count: 1), hub.seen[1])
    }

    func testAnOlderHubGetsTheNotchesOneByOneAndIsRemembered() async throws {
        hub.answer = { $0.count > 1 ? ApiError(status: 400, code: "bad_input") : nil }
        let first = try await Wheel.deliver(hub, address: "h/w/0.0", n: Notches(up: false, x: 5, y: 3, count: 3), counted: true)
        XCTAssertFalse(first)
        XCTAssertEqual(4, hub.seen.count)
        XCTAssertEqual(3, hub.seen[0].count)
        for i in 1...3 { XCTAssertEqual(1, hub.seen[i].count) }
        let second = try await Wheel.deliver(hub, address: "h/w/0.0", n: Notches(up: false, x: 5, y: 3, count: 2), counted: false)
        XCTAssertFalse(second)
        XCTAssertEqual(6, hub.seen.count)
        XCTAssertEqual(1, hub.seen[4].count)
    }

    func testAPaneWithoutTheMouseRefusesTheSingleNotchTooAndThatGoesThrough() async {
        hub.answer = { _ in ApiError(status: 400, code: "bad_input") }
        let pane = await refusal(try await Wheel.deliver(hub, address: "h/w/0.0", n: Notches(up: false, x: 5, y: 3, count: 3), counted: true))
        XCTAssertEqual("bad_input", pane?.code)
        XCTAssertEqual(2, hub.seen.count)
        hub.answer = { _ in ApiError(status: 400, code: "bad_json") }
        let old = await refusal(try await Wheel.deliver(hub, address: "h/w/0.0", n: Notches(up: false, x: 5, y: 3, count: 3), counted: true))
        XCTAssertEqual("bad_json", old?.code)
        XCTAssertEqual(3, hub.seen.count)
    }

    // MARK: a drag on a pane's body

    private func pane(mode: String, mouse: Bool?) -> Pane {
        Pane(host: "alice-laptop", address: "alice-laptop/work/0.0", session: "work", windowIndex: 0, window: "w", paneIndex: 0,
             paneId: "%1", width: 80, height: 24, title: "t", command: "claude", mode: mode, alias: "", activity: 0,
             attention: nil, mouse: mouse)
    }

    func testOnlyAWritablePaneWithTheMouseTakesTheDragAsItsWheel() {
        XCTAssertTrue(Wheel.drags(pane(mode: "write", mouse: true)))
        // A read-only pane sends nothing, even where its program has the mouse.
        XCTAssertFalse(Wheel.drags(pane(mode: "read", mouse: true)))
        // Without the mouse, or where the hub does not say, the body scrolls locally.
        XCTAssertFalse(Wheel.drags(pane(mode: "write", mouse: false)))
        XCTAssertFalse(Wheel.drags(pane(mode: "write", mouse: nil)))
        XCTAssertFalse(Wheel.drags(nil))
    }

    func testANotchPerRowOfTravelTheRestKeptForTheNextMove() {
        var d = WheelDrag(row: 20)
        XCTAssertEqual(0, d.moved(dx: 0, dy: 5), "under the slop nothing is decided")
        XCTAssertEqual(0, d.moved(dx: 0, dy: 19), "less than a row")
        XCTAssertEqual(1, d.moved(dx: 0, dy: 25), "down: the wheel goes up")
        XCTAssertEqual(2, d.moved(dx: 2, dy: 65))
        XCTAssertEqual(0, d.moved(dx: 2, dy: 79))
        // Back up the other way: the notches go down, counted from where the last one was.
        XCTAssertEqual(-2, d.moved(dx: 2, dy: 19))
        XCTAssertEqual(-5, d.moved(dx: 0, dy: -81))
    }

    func testAFastDragGivesManyNotchesAtOnceAndTheQueueCapsEachRequest() {
        var d = WheelDrag(row: 10)
        let n = d.moved(dx: 0, dy: -1234)
        XCTAssertEqual(-123, n)
        let q = WheelQueue()
        q.add(n > 0, x: 5, y: 3, count: abs(n))
        var counts: [Int] = []
        while let e = q.next() {
            XCTAssertEqual("wheeldown", e.button)
            counts.append(e.count)
        }
        XCTAssertEqual([50, 50, 23], counts)
        XCTAssertTrue(counts.allSatisfy { $0 <= Input.maxWheel })
    }

    func testASidewaysDragIsNotTheWheels() {
        var d = WheelDrag(row: 20)
        XCTAssertEqual(0, d.moved(dx: 30, dy: 12))
        XCTAssertEqual(0, d.moved(dx: 90, dy: 200), "decided once, at the slop")
        var zero = WheelDrag(row: 0)
        XCTAssertEqual(0, zero.moved(dx: 0, dy: 500))
        var odd = WheelDrag(row: 20)
        XCTAssertEqual(0, odd.moved(dx: 0, dy: .nan))
        XCTAssertEqual(0, odd.moved(dx: 0, dy: .infinity))
    }
}
