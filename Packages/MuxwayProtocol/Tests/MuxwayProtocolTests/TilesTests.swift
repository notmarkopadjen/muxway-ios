import XCTest
@testable import MuxwayProtocol

private typealias Node = WindowLayout.Node
private func leaf(_ i: Int) -> Node { .leaf(index: i) }
private func split(_ horizontal: Bool, _ children: [Node], _ key: String = "") -> Node { .split(horizontal: horizontal, children: children, key: key) }

final class TilesTests: XCTestCase {
    private let row = Tiles.relabel(split(true, [leaf(0), leaf(1), leaf(2)]))

    private func assertNear(_ want: [Double], _ got: [Double], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(want.count, got.count, file: file, line: line)
        for (a, b) in zip(want, got) { XCTAssertEqual(a, b, accuracy: 1e-9, file: file, line: line) }
    }

    func testTheMiddleIsASwapAndTheEdgesSplit() {
        XCTAssertEqual(Tiles.Zone.swap, Tiles.zoneAt(0.5, y: 0.5))
        XCTAssertEqual(Tiles.Zone.bottom, Tiles.zoneAt(0.5, y: 0.9))
        XCTAssertEqual(Tiles.Zone.top, Tiles.zoneAt(0.5, y: 0.05))
        XCTAssertEqual(Tiles.Zone.left, Tiles.zoneAt(0.1, y: 0.5))
        XCTAssertEqual(Tiles.Zone.right, Tiles.zoneAt(0.95, y: 0.6))
    }

    func testADropSplitsTheTargetAndClosesTheOldPlace() {
        XCTAssertEqual(split(true, [split(false, [leaf(0), leaf(2)], "r.0"), leaf(1)], "r"), Tiles.dropOn(row, from: 2, to: 0, zone: .bottom))
        XCTAssertEqual(split(true, [split(false, [leaf(2), leaf(0)], "r.0"), leaf(1)], "r"), Tiles.dropOn(row, from: 2, to: 0, zone: .top))
        // Across, and a split left with one child gives way.
        let t = Tiles.dropOn(row, from: 2, to: 0, zone: .bottom)
        XCTAssertEqual(split(true, [leaf(0), leaf(1), leaf(2)], "r"), Tiles.dropOn(t, from: 2, to: 1, zone: .right))
        XCTAssertEqual(row, Tiles.dropOn(row, from: 1, to: 1, zone: .left))
    }

    // A tab of a pane not open: the new leaf comes in where the drop says, and nothing else
    // moves. A single tile is a leaf with no split.
    func testANewLeafComesInBesideATileOrAcrossASplit() {
        XCTAssertEqual(split(true, [leaf(0), leaf(1)], "r"), Tiles.dropOn(leaf(0), from: 1, to: 0, zone: .right))
        XCTAssertEqual(split(false, [leaf(0), leaf(1)], "r"), Tiles.dropOn(leaf(0), from: 1, to: 0, zone: .bottom))
        XCTAssertEqual(split(true, [leaf(0), leaf(3), leaf(1), leaf(2)], "r"), Tiles.dropOn(row, from: 3, to: 1, zone: .left))
        XCTAssertEqual(split(true, [leaf(0), split(false, [leaf(1), leaf(3)], "r.1"), leaf(2)], "r"), Tiles.dropOn(row, from: 3, to: 1, zone: .bottom))
        XCTAssertEqual(split(false, [split(true, [leaf(0), leaf(1), leaf(2)], "r.0"), leaf(3)], "r"), Tiles.across(row, at: 3, key: "r", horizontal: false, first: false))
        XCTAssertEqual(split(true, [leaf(3), leaf(0), leaf(1), leaf(2)], "r"), Tiles.across(row, at: 3, key: "r", horizontal: true, first: true))
        // Across the whole view: a leaf of the root split, which runs the other way; laid again, nothing moves.
        let wide = Tiles.across(row, at: 3, key: "r", horizontal: false, first: false)
        XCTAssertTrue(Tiles.isAcross(wide, at: 3, horizontal: false))
        XCTAssertFalse(Tiles.isAcross(wide, at: 3, horizontal: true))
        XCTAssertFalse(Tiles.isAcross(wide, at: 0, horizontal: false))
        XCTAssertTrue(Tiles.isAcross(row, at: 0, horizontal: true))
        XCTAssertFalse(Tiles.isAcross(leaf(0), at: 0, horizontal: true))
        XCTAssertEqual(wide, Tiles.across(wide, at: 3, key: "r", horizontal: false, first: false))
        XCTAssertEqual(4, Tiles.leaves(Tiles.dropOn(row, from: 3, to: 1, zone: .bottom)).count)
    }

    func testAClosedTileIsPrunedAndTheRestRenumbered() {
        let t = Tiles.dropOn(row, from: 2, to: 0, zone: .bottom)
        XCTAssertEqual(split(true, [leaf(1), leaf(0)], "r"), Tiles.prune(t, at: 0))
        XCTAssertEqual(leaf(0), Tiles.prune(split(true, [leaf(0), leaf(1)], "r"), at: 1))
    }

    func testTheHostsLayoutBecomesTheTreeWithItsShares() throws {
        // .1 over .2 on the left, .0 down the right: tiles open as .0, .1, .2.
        let layout = "abcd,197x41,0,0{98x41,0,0[98x20,0,0,25,98x20,0,21,26],98x41,99,0,14}"
        let h = try XCTUnwrap(Tiles.fromHost(layout, ids: ["%14", "%25", "%26"]))
        XCTAssertEqual(split(true, [split(false, [leaf(1), leaf(2)], "r.0"), leaf(0)], "r"), h.node)
        XCTAssertEqual([0.5, 0.5], h.weights["r"])
        XCTAssertNil(Tiles.fromHost(layout, ids: ["%14", "%25"]))
        XCTAssertNil(Tiles.fromHost("junk", ids: ["%14"]))
        XCTAssertNil(Tiles.fromHost(layout, ids: ["%14", "%25", "%26", "%27"]))
        // A split within a cell of even is even; a wider one keeps its fractions.
        let u = try XCTUnwrap(Tiles.fromHost("4e55,100x30,0,0{70x30,0,0,3,29x30,71,0,4}", ids: ["%3", "%4"]))
        XCTAssertEqual([70.0 / 99, 29.0 / 99], u.weights["r"])
        // Round trip through the proportional layout.
        let ids = ["%14", "%25", "%26"]
        let back = try XCTUnwrap(Tiles.fromHost(try Tiles.layoutFor(h.node, weights: h.weights, ids: ids), ids: ids))
        XCTAssertTrue(Tiles.sameTree(back.node, b: h.node))
        XCTAssertTrue(Tiles.nearWeights(h.node, a: back.weights, b: h.weights, by: 0.01))
        // A moved tile is another tree; other shares are not near.
        let swapped = try XCTUnwrap(Tiles.fromHost(layout, ids: ["%25", "%14", "%26"]))
        XCTAssertFalse(Tiles.sameTree(h.node, b: swapped.node))
        XCTAssertFalse(Tiles.nearWeights(h.node, a: h.weights, b: ["r": [0.6, 0.4]], by: 0.03))
    }

    func testTmuxsLayoutStringsParseAndJunkDoesNot() throws {
        let p = try XCTUnwrap(WindowLayout.parse("dddb,200x50,0,0{100x50,0,0[100x25,0,0,1,100x24,0,26,3],99x50,101,0,2}"))
        XCTAssertEqual(["%1", "%3", "%2"], WindowLayout.panes(p).map { $0.id })
        XCTAssertEqual(200, p.w)
        for bad in ["", "a87d", "a87d,100x30", "a87d,100x30,0,0", "a87d,100x30,0,0{50x30,0,0,3", "a87d,100x30,0,0,1,junk", "100x30,0,0,1", "a87d,100x30,0,0,1;x"] {
            XCTAssertNil(WindowLayout.parse(bad), bad)
        }
    }

    func testATileLaidAcrossTakesTheWholeSplit() {
        let t = split(true, [split(false, [leaf(1), leaf(2)], "r.0"), leaf(0)], "r")
        XCTAssertEqual(split(false, [split(true, [leaf(1), leaf(0)], "r.0"), leaf(2)], "r"), Tiles.across(t, at: 2, key: "r", horizontal: false, first: false))
        XCTAssertEqual(split(false, [leaf(0), leaf(1), leaf(2)], "r"), Tiles.across(t, at: 0, key: "r", horizontal: false, first: true))
        XCTAssertEqual(split(true, [leaf(2), leaf(1), leaf(0)], "r"), Tiles.across(t, at: 1, key: "r.0", horizontal: true, first: false))
        XCTAssertEqual(t, Tiles.across(t, at: 0, key: "nope", horizontal: false, first: true))
    }

    func testSharesDragWithAFloorAndRectsPlaceTheTiles() {
        assertNear([0.6, 0.4], Tiles.drag([0.5, 0.5], k: 0, delta: 0.1))
        assertNear([0.85, 0.15], Tiles.drag([0.5, 0.5], k: 0, delta: 0.9))
        XCTAssertEqual([0.5, 0.5], Tiles.drag([0.5, 0.5], k: 1, delta: 0.1))
        let t = split(true, [split(false, [leaf(1), leaf(2)], "r.0"), leaf(0)], "r")
        let r = Tiles.rects(t, weights: ["r": [0.6, 0.4]])
        XCTAssertEqual(Tiles.Rect(x: 0.6, y: 0, w: 0.4, h: 1), r[0])
        XCTAssertEqual(Tiles.Rect(x: 0, y: 0.5, w: 0.6, h: 0.5), r[2])
        XCTAssertEqual("r", Tiles.rootKey(t))
        XCTAssertNil(Tiles.rootKey(leaf(0)))
    }
}
