import XCTest
@testable import MuxwayProtocol

/// f3: the tile layout with reserved regions: no fold, a fold along each axis, active and
/// inactive, one to four tiles.
final class TileLayoutTests: XCTestCase {
    private typealias Node = WindowLayout.Node
    private let w = 900.0, h = 600.0
    private let vertical = Tiles.Rect(x: 440, y: 0, w: 20, h: 600)
    private let across = Tiles.Rect(x: 0, y: 290, w: 900, h: 20)

    private func row(_ n: Int) -> Node { .split(horizontal: true, children: (0..<n).map { .leaf(index: $0) }, key: "r") }
    private func column(_ n: Int) -> Node { .split(horizontal: false, children: (0..<n).map { .leaf(index: $0) }, key: "r") }

    private func intersects(_ a: Tiles.Rect, _ b: Tiles.Rect) -> Bool {
        a.x < b.x + b.w - 0.001 && b.x < a.x + a.w - 0.001 && a.y < b.y + b.h - 0.001 && b.y < a.y + a.h - 0.001
    }

    func testWithoutAFoldTheSharesAreTheFrames() {
        let placed = TileLayout.place(row(2), weights: ["r": [0.25, 0.75]], width: w, height: h)
        XCTAssertEqual(placed[0]?.frame, Tiles.Rect(x: 0, y: 0, w: 225, h: 600))
        XCTAssertEqual(placed[1]?.frame, Tiles.Rect(x: 225, y: 0, w: 675, h: 600))
        XCTAssertNil(placed[0]?.headerGap)
    }

    func testAnInactiveFoldChangesNothing() {
        let flat = TileLayout.place(row(2), weights: ["r": [0.25, 0.75]], width: w, height: h)
        let folded = TileLayout.place(row(2), weights: ["r": [0.25, 0.75]], width: w, height: h, fold: .init(frame: vertical, active: false))
        XCTAssertEqual(flat, folded)
    }

    func testTheRootDividerSitsOnAnActiveVerticalFold() {
        for n in 2...4 {
            let placed = TileLayout.place(row(n), weights: [:], width: w, height: h, fold: .init(frame: vertical, active: true))
            XCTAssertEqual(placed.count, n)
            for (i, p) in placed {
                XCTAssertFalse(intersects(p.frame, vertical), "tile \(i) of \(n) lies in the fold")
                XCTAssertNil(p.headerGap)
                XCTAssertGreaterThan(p.frame.w, 0)
            }
            // Something stands on each side.
            XCTAssertTrue(placed.values.contains { $0.frame.x + $0.frame.w <= 440.001 })
            XCTAssertTrue(placed.values.contains { $0.frame.x >= 459.999 })
        }
    }

    func testTwoTilesSplitEvenlyAtTheFold() {
        let placed = TileLayout.place(row(2), weights: ["r": [0.3, 0.7]], width: w, height: h, fold: .init(frame: vertical, active: true))
        XCTAssertEqual(placed[0]?.frame, Tiles.Rect(x: 0, y: 0, w: 440, h: 600))
        XCTAssertEqual(placed[1]?.frame, Tiles.Rect(x: 460, y: 0, w: 440, h: 600))
    }

    func testADraggedShareComesBackWhenTheFoldGoesInactive() {
        let weights = ["r": [0.3, 0.7]]
        _ = TileLayout.place(row(2), weights: weights, width: w, height: h, fold: .init(frame: vertical, active: true))
        let flat = TileLayout.place(row(2), weights: weights, width: w, height: h, fold: .init(frame: vertical, active: false))
        XCTAssertEqual(flat[0]?.frame.w ?? 0, 270, accuracy: 0.001)
        XCTAssertEqual(flat[1]?.frame.w ?? 0, 630, accuracy: 0.001)
    }

    func testSharesOnOneSideOfTheFoldKeepTheirProportion() {
        // Three in a row, the fold nearest the second divider: two tiles left of it, 1:2.
        let placed = TileLayout.place(row(3), weights: ["r": [0.2, 0.4, 0.4]], width: w, height: h, fold: .init(frame: vertical, active: true))
        XCTAssertEqual(placed[0]?.frame.w ?? 0, 440.0 / 3, accuracy: 0.001)
        XCTAssertEqual(placed[1]?.frame.w ?? 0, 440.0 * 2 / 3, accuracy: 0.001)
        XCTAssertEqual(placed[2]?.frame, Tiles.Rect(x: 460, y: 0, w: 440, h: 600))
    }

    func testANestedSplitIsLaidOutInsideItsSide() {
        // main-left: one tile left, two stacked right.
        let node: Node = .split(horizontal: true, children: [.leaf(index: 0), .split(horizontal: false, children: [.leaf(index: 1), .leaf(index: 2)], key: "r1")], key: "r")
        let placed = TileLayout.place(node, weights: [:], width: w, height: h, fold: .init(frame: vertical, active: true))
        XCTAssertEqual(placed[0]?.frame, Tiles.Rect(x: 0, y: 0, w: 440, h: 600))
        XCTAssertEqual(placed[1]?.frame, Tiles.Rect(x: 460, y: 0, w: 440, h: 300))
        XCTAssertEqual(placed[2]?.frame, Tiles.Rect(x: 460, y: 300, w: 440, h: 300))
    }

    func testAStackedRootTakesAFoldThatLiesAcross() {
        let placed = TileLayout.place(column(2), weights: ["r": [0.7, 0.3]], width: w, height: h, fold: .init(frame: across, active: true))
        XCTAssertEqual(placed[0]?.frame, Tiles.Rect(x: 0, y: 0, w: 900, h: 290))
        XCTAssertEqual(placed[1]?.frame, Tiles.Rect(x: 0, y: 310, w: 900, h: 290))
    }

    func testOneTileStaysAcrossTheFoldAndItsHeaderKeepsClear() {
        let placed = TileLayout.place(.leaf(index: 0), weights: [:], width: w, height: h, fold: .init(frame: vertical, active: true))
        XCTAssertEqual(placed[0]?.frame, Tiles.Rect(x: 0, y: 0, w: 900, h: 600))
        XCTAssertEqual(placed[0]?.headerGap, 440.0...460.0)
    }

    func testAColumnAcrossAVerticalFoldKeepsEveryHeaderClearOfIt() {
        // The root runs the other way: no divider can go onto the fold, so each tile spans it.
        let placed = TileLayout.place(column(2), weights: [:], width: w, height: h, fold: .init(frame: vertical, active: true))
        XCTAssertEqual(placed[0]?.frame, Tiles.Rect(x: 0, y: 0, w: 900, h: 300))
        XCTAssertEqual(placed[0]?.headerGap, 440.0...460.0)
        XCTAssertEqual(placed[1]?.headerGap, 440.0...460.0)
    }

    func testAFoldOutsideTheAreaIsNoFold() {
        let outside = Tiles.Rect(x: 900, y: 0, w: 20, h: 600)
        let placed = TileLayout.place(row(2), weights: [:], width: w, height: h, fold: .init(frame: outside, active: true))
        XCTAssertEqual(placed[0]?.frame.w ?? 0, 450, accuracy: 0.001)
    }

    func testNoAreaPlacesNothing() {
        XCTAssertTrue(TileLayout.place(row(2), weights: [:], width: 0, height: h).isEmpty)
    }

    func testSeatedLikeALaptopTheDeckTakesThePartBelowTheFold() {
        let seat = TileLayout.seat(height: h, fold: .init(frame: across, active: true))
        XCTAssertEqual(seat?.tiles, 290)
        XCTAssertEqual(seat?.deck, 310)
        XCTAssertNil(TileLayout.seat(height: h, fold: .init(frame: across, active: false)))
        XCTAssertNil(TileLayout.seat(height: h, fold: .init(frame: vertical, active: true)))
        XCTAssertNil(TileLayout.seat(height: h, fold: nil))
        // Too little above the fold to hold a tile.
        XCTAssertNil(TileLayout.seat(height: h, fold: .init(frame: Tiles.Rect(x: 0, y: 40, w: 900, h: 20), active: true)))
    }

    func testEverySplitHasABarBetweenNeighbours() {
        let node: Node = .split(horizontal: true, children: [.leaf(index: 0), .split(horizontal: false, children: [.leaf(index: 1), .leaf(index: 2)], key: "r1")], key: "r")
        let handles = TileLayout.handles(node, weights: ["r": [0.25, 0.75]])
        XCTAssertEqual(handles.count, 2)
        let root = handles.first { $0.key == "r" }
        XCTAssertEqual(root?.at ?? 0, 0.25, accuracy: 0.0001)
        XCTAssertEqual(root?.horizontal, true)
        let inner = handles.first { $0.key == "r1" }
        XCTAssertEqual(inner?.at ?? 0, 0.5, accuracy: 0.0001)
        XCTAssertEqual(inner?.from ?? 0, 0.25, accuracy: 0.0001)
        XCTAssertEqual(inner?.along ?? 0, 1, accuracy: 0.0001)
        XCTAssertTrue(TileLayout.handles(.leaf(index: 0), weights: [:]).isEmpty)
    }
}
