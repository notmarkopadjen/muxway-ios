import XCTest
@testable import MuxwayProtocol

private typealias Node = WindowLayout.Node
private func leaf(_ i: Int) -> Node { .leaf(index: i) }
private func split(_ horizontal: Bool, _ children: [Node], _ key: String = "") -> Node { .split(horizontal: horizontal, children: children, key: key) }

final class DeskTests: XCTestCase {
    private let a = "alice-laptop/work/0.0"
    private let b = "alice-laptop/work/0.1"
    private let c = "alice-laptop/work/0.2"
    private var two: Desk {
        Desk(panes: [a, b], focused: b, arrangement: "custom", tree: split(true, [leaf(0), leaf(1)], "r"), weights: ["r": [0.6, 0.4]],
             order: [b, a], updated: 1767225600, by: "web", rev: 12)
    }

    private func copy(_ d: Desk, _ change: (inout Desk) -> Void) -> Desk {
        var c = d
        change(&c)
        return c
    }

    func testEqualDesksSayTheSameWhoeverWroteThemAndWhen() {
        XCTAssertTrue(Desks.same(two, b: copy(two) { $0.by = "phone"; $0.rev = 13; $0.updated = 1 }))
        XCTAssertFalse(Desks.same(two, b: copy(two) { $0.focused = a }))
        XCTAssertFalse(Desks.same(two, b: copy(two) { $0.weights = ["r": [0.5, 0.5]] }))
        XCTAssertFalse(Desks.same(two, b: copy(two) { $0.order = [] }))
        XCTAssertFalse(Desks.same(two, b: nil))
        XCTAssertEqual([a, b], Desks.panesOf(two))
        XCTAssertEqual([], Desks.panesOf(Desk(view: "window", window: "alice-laptop/work/0")))
        XCTAssertTrue(Desks.holds(two))
        XCTAssertTrue(Desks.holds(Desk(view: "window", window: "alice-laptop/work/0")))
        XCTAssertFalse(Desks.holds(Desk()))
        XCTAssertFalse(Desks.holds(nil))
    }

    func testTheRowsWordsAreTheWebs() {
        XCTAssertEqual("desk", Desks.words(nil))
        XCTAssertEqual("desk · empty", Desks.words(Desk()))
        XCTAssertEqual("desk · 2 panes · custom · by web", Desks.words(two))
        XCTAssertEqual("desk · the list", Desks.words(Desk(view: "list", order: [a])))
        XCTAssertEqual("desk · 1 pane", Desks.words(Desk(panes: [a], arrangement: "row")))
        XCTAssertEqual("desk · the window alice-laptop/work/0", Desks.words(Desk(view: "window", window: "alice-laptop/work/0")))
    }

    func testAListDeskKeepsTheOrderAndOpensNothing() throws {
        // An older hub's minimised row is left alone: the row is the listing's parked panes.
        let d = try Json.desk(#"{"desk":{"view":"list","minimised":["\#(a)"],"order":["\#(a)"],"rev":3}}"#)
        XCTAssertEqual("list", d.view)
        XCTAssertEqual([a], d.order)
        XCTAssertEqual([], Desks.panesOf(d))
        XCTAssertEqual(false, Desks.holds(d))
        let back = try Json.desk(#"{"desk":\#(Json.deskBody(d))}"#)
        XCTAssertEqual(Desks.body(d), Desks.body(back))
    }

    func testTheTreeRoundTripsThroughTheHubsJson() throws {
        let body = Json.deskBody(two)
        let back = try Json.desk(#"{"desk":\#(body.dropLast(1)),"updated":1767225600,"by":"web","rev":12}}"#)
        XCTAssertEqual(two, back)
        // An older hub's minimised row is left alone, and none is ever written.
        XCTAssertEqual(two, try Json.desk(#"{"desk":\#(body.dropLast(1)),"minimised":["\#(c)"],"updated":1767225600,"by":"web","rev":12}}"#))
        XCTAssertFalse(body.contains("minimised"))
        // Nested, both ways: the main pane left, two stacked beside it.
        let three = Desk(panes: [a, b, c], focused: a, arrangement: "custom", tree: split(true, [leaf(0), split(false, [leaf(1), leaf(2)], "r.1")], "r"),
                         weights: ["r": [0.6, 0.4], "r.1": [0.5, 0.5]])
        XCTAssertEqual(three, try Json.desk(#"{"desk":\#(Json.deskBody(three))}"#))
        XCTAssertFalse(body.contains("rev"))
        XCTAssertFalse(body.contains("updated"))
        XCTAssertFalse(body.contains("\"by\""))
        // A window desk carries the window and the focus alone.
        let w = Desk(view: "window", focused: c, window: "alice-laptop/work/0")
        XCTAssertEqual(w, try Json.desk(#"{"desk":\#(Json.deskBody(w))}"#))
        XCTAssertFalse(Json.deskBody(w).contains("panes"))
    }

    func testATreeIsWellShapedForItsTilesOrItIsNone() {
        XCTAssertTrue(Desks.validTree(split(true, [leaf(0), leaf(1)], "r"), n: 2))
        XCTAssertTrue(Desks.validTree(leaf(0), n: 1))
        XCTAssertFalse(Desks.validTree(split(true, [leaf(0), leaf(1)], "r"), n: 3))
        XCTAssertFalse(Desks.validTree(split(true, [leaf(0), leaf(0)], "r"), n: 2))
        XCTAssertFalse(Desks.validTree(split(true, [leaf(0), leaf(2)], "r"), n: 2))
        XCTAssertFalse(Desks.validTree(split(true, [leaf(0), leaf(1)], ""), n: 2))
        XCTAssertFalse(Desks.validTree(split(true, [leaf(0), leaf(1)], String(repeating: "k", count: 17)), n: 2))
        XCTAssertFalse(Desks.validTree(split(true, [leaf(0)], "r"), n: 1))
        XCTAssertTrue(Desks.validWeights(["r": [0.2, 0.8]]))
        XCTAssertFalse(Desks.validWeights(["r": [2, 0.5]]))
        XCTAssertFalse(Desks.validWeights(["r": [1]]))
        XCTAssertFalse(Desks.validWeights([String(repeating: "k", count: 17): [0.5, 0.5]]))
    }

    func testAHostileDeskIsReadAsFarAsItIsSane() throws {
        // Five panes: none; a bad address and a repeated one are left out; the focus must be a pane.
        let five = try Json.desk(#"{"desk":{"view":"panes","panes":["\#(a)","\#(b)","\#(c)","alice-laptop/work/0.3","alice-laptop/work/0.4"],"focused":"\#(a)"}}"#)
        XCTAssertEqual([], five.panes)
        XCTAssertEqual("", five.focused)
        let odd = try Json.desk(#"{"desk":{"view":"panes","panes":["\#(a)","alice laptop/x/0.0","\#(a)","\#(b)"],"focused":"\#(c)","arrangement":"spiral"}}"#)
        XCTAssertEqual([a, b], odd.panes)
        XCTAssertEqual("", odd.focused)
        XCTAssertEqual("", odd.arrangement)
        // A tree with the wrong leaves is none, and custom with it; a weight of two drops the weights.
        let tree = try Json.desk(#"{"desk":{"view":"panes","panes":["\#(a)","\#(b)"],"arrangement":"custom","tree":{"kind":"h","key":"r","children":[0]},"weights":{"r":[2,0.5]}}}"#)
        XCTAssertNil(tree.tree)
        XCTAssertEqual("", tree.arrangement)
        XCTAssertEqual([:], tree.weights)
        // A long key, a deep nest, an unknown kind: no tree.
        XCTAssertNil(try Json.desk(#"{"desk":{"view":"panes","panes":["\#(a)","\#(b)"],"tree":{"kind":"h","key":"\#(String(repeating: "k", count: 40))","children":[0,1]}}}"#).tree)
        XCTAssertNil(try Json.desk(#"{"desk":{"view":"panes","panes":["\#(a)","\#(b)"],"tree":{"kind":"x","key":"r","children":[0,1]}}}"#).tree)
        // A nest deeper than the hub takes is no tree, and does not run the reader out of stack.
        let deep = (1...200).reduce("0") { inner, _ in #"{"kind":"h","key":"r","children":[\#(inner),1]}"# }
        XCTAssertNil(try Json.desk(#"{"desk":{"view":"panes","panes":["\#(a)","\#(b)"],"tree":\#(deep)}}"#).tree)
        // by is cleaned and bounded; a view the phone does not know is panes; rev never negative.
        let by = try Json.desk(#"{"desk":{"view":"board","by":"we\u0007b\#(String(repeating: "x", count: 100))","rev":-3}}"#)
        XCTAssertEqual("panes", by.view)
        XCTAssertEqual(64, by.by.utf16.count)
        XCTAssertFalse(by.by.contains("\u{07}"))
        XCTAssertEqual(0, by.rev)
        // A window desk needs a window address.
        XCTAssertEqual("", try Json.desk(#"{"desk":{"view":"window","window":"../x"}}"#).window)
        XCTAssertEqual("alice-laptop/work/0", try Json.desk(#"{"desk":{"view":"window","window":"alice-laptop/work/0"}}"#).window)
    }

    func testAViewInUseHoldsAnotherClientsDeskForHalfAMinuteFromTheLastUse() {
        let used: Int64 = 1_767_225_600_000
        XCTAssertEqual(30_000, Desks.useMs)
        XCTAssertEqual(30_000, Desks.holdMs(used, now: used))
        XCTAssertEqual(29_000, Desks.holdMs(used, now: used + 1_000))
        XCTAssertEqual(1, Desks.holdMs(used, now: used + 29_999))
        // Quiet again: applied at once.
        XCTAssertEqual(0, Desks.holdMs(used, now: used + 30_000))
        XCTAssertEqual(0, Desks.holdMs(used, now: used + 600_000))
        // A view never used holds nothing; a clock that went back does not hold for ever.
        XCTAssertEqual(0, Desks.holdMs(0, now: used))
        XCTAssertEqual(30_000, Desks.holdMs(used, now: used - 3_600_000))
    }
}
