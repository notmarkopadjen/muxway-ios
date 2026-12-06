import XCTest
@testable import MuxwayProtocol

private typealias Node = WindowLayout.Node
private typealias Size = WindowLayout.Size
private func leaf(_ i: Int) -> Node { .leaf(index: i) }
private func split(_ horizontal: Bool, _ children: [Node], _ key: String = "") -> Node { .split(horizontal: horizontal, children: children, key: key) }

final class WindowLayoutTests: XCTestCase {
    private let ids = ["%3", "%4", "%5"]
    private let mainLeft = split(true, [leaf(0), split(false, [leaf(1), leaf(2)])])
    private let mainTop = split(false, [leaf(0), split(true, [leaf(1), leaf(2)])])

    func testTheChecksumIsTmuxsOwn() {
        // Both strings are tmux's, checksums included.
        XCTAssertEqual("a87d", WindowLayout.checksum("100x30,0,0,0"))
        XCTAssertEqual("dddb", WindowLayout.checksum("200x50,0,0{100x50,0,0[100x25,0,0,1,100x24,0,26,3],99x50,101,0,2}"))
    }

    func testEachPaneGetsTheCellsItsTileHoldsASplitTheSumAlongItAndTheLeastAcross() throws {
        let r = try WindowLayout.exact(mainLeft, sizes: [Size(cols: 60, rows: 40), Size(cols: 60, rows: 19), Size(cols: 60, rows: 19)], ids: ids)
        XCTAssertEqual(121, r.cols)
        XCTAssertEqual(39, r.rows)
        XCTAssertTrue(Rx("^[0-9a-f]{4},121x39,0,0\\{60x39,0,0,3,60x39,0,0\\[60x19,0,0,4,60x19,0,0,5\\]\\}$").matches(r.layout), r.layout)
        XCTAssertEqual([Size(cols: 60, rows: 39), Size(cols: 60, rows: 19), Size(cols: 60, rows: 19)], r.sizes)
        let column = try WindowLayout.exact(split(false, [leaf(0), leaf(1)]), sizes: [Size(cols: 80, rows: 24), Size(cols: 70, rows: 20)], ids: Array(ids.prefix(2)))
        XCTAssertTrue(Rx("^[0-9a-f]{4},70x45,0,0\\[70x24,0,0,3,70x20,0,0,4\\]$").matches(column.layout), column.layout)
        let comma = try XCTUnwrap(column.layout.firstIndex(of: ","))
        XCTAssertEqual(WindowLayout.checksum(String(column.layout[column.layout.index(after: comma)...])), String(column.layout[..<comma]))
    }

    func testAStackIsScaledDownToTheTileAcrossFromItNeverUp() throws {
        let r = try WindowLayout.exact(mainLeft, sizes: [Size(cols: 60, rows: 30), Size(cols: 60, rows: 20), Size(cols: 60, rows: 20)], ids: ids)
        XCTAssertEqual(30, r.rows)
        XCTAssertTrue(r.layout.hasSuffix("[60x15,0,0,4,60x14,0,0,5]}"), r.layout)
        XCTAssertEqual([Size(cols: 60, rows: 30), Size(cols: 60, rows: 15), Size(cols: 60, rows: 14)], r.sizes)
    }

    func testALoneTileAndAGridAreCells() throws {
        let one = try WindowLayout.exact(leaf(0), sizes: [Size(cols: 40, rows: 12)], ids: ["%7"])
        XCTAssertTrue(Rx("^[0-9a-f]{4},40x12,0,0,7$").matches(one.layout), one.layout)
        let grid = split(false, [split(true, [leaf(0), leaf(1)]), split(true, [leaf(2), leaf(3)])])
        let r = try WindowLayout.exact(grid, sizes: Array(repeating: Size(cols: 40, rows: 10), count: 4), ids: ["%1", "%2", "%3", "%4"])
        XCTAssertEqual(81, r.cols)
        XCTAssertEqual(21, r.rows)
        XCTAssertTrue(r.layout.hasSuffix("81x21,0,0[81x10,0,0{40x10,0,0,1,40x10,0,0,2},81x10,0,0{40x10,0,0,3,40x10,0,0,4}]"), r.layout)
    }

    func testTheTilesAlongTheBottomAreNamed() {
        XCTAssertEqual([0, 2], WindowLayout.bottomLeaves(mainLeft))
        XCTAssertEqual([1, 2], WindowLayout.bottomLeaves(mainTop))
        XCTAssertEqual([0, 1], WindowLayout.bottomLeaves(split(true, [leaf(0), leaf(1)])))
        XCTAssertEqual([1], WindowLayout.bottomLeaves(split(false, [leaf(0), leaf(1)])))
        XCTAssertEqual([0], WindowLayout.bottomLeaves(leaf(0)))
    }

    func testOnlyTmuxsPaneIdsGoIntoALayout() {
        XCTAssertThrowsError(try WindowLayout.exact(leaf(0), sizes: [Size(cols: 40, rows: 12)], ids: ["7"])) {
            XCTAssertEqual($0 as? WindowLayout.Invalid, WindowLayout.Invalid(what: "pane id"))
        }
        XCTAssertThrowsError(try WindowLayout.exact(leaf(0), sizes: [Size(cols: 40, rows: 12)], ids: ["%7,junk"])) {
            XCTAssertEqual($0 as? WindowLayout.Invalid, WindowLayout.Invalid(what: "pane id"))
        }
    }

    // Not in the Kotlin, where a tile the lists lack is an exception of the runtime's: here it is refused.
    func testATileTheListsLackIsRefused() {
        XCTAssertThrowsError(try WindowLayout.exact(leaf(1), sizes: [Size(cols: 40, rows: 12)], ids: ["%7"])) {
            XCTAssertEqual($0 as? WindowLayout.Invalid, WindowLayout.Invalid(what: "index"))
        }
        XCTAssertThrowsError(try Tiles.layoutFor(leaf(1), weights: [:], ids: ["%7"]))
    }
}
