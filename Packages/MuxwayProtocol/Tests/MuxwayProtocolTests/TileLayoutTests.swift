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

    // The tiles' view of the open iPhone Duo as the app reported it on 2026-12-07
    // (`size 669x559; division 0,320,669,40 off; occlusion 611,542,37,58 off`), where the first
    // of two tiles was seen squeezed to a sliver in one orientation. The division is inactive,
    // so nothing is laid around it; an occlusion region is not this layout's to know at all.
    func testTwoTilesOnTheOpenDuoShareTheAreaWhateverTheInactiveFoldSays() {
        // (width, height, the inactive division): the reported orientation and the same turned.
        let cases: [(Double, Double, Tiles.Rect)] = [
            (669, 559, Tiles.Rect(x: 0, y: 320, w: 669, h: 40)),
            (559, 669, Tiles.Rect(x: 320, y: 0, w: 40, h: 669)),
        ]
        for (width, height, division) in cases {
            for node in [row(2), column(2)] {
                let fold = TileLayout.Fold(frame: division, active: false)
                let placed = TileLayout.place(node, weights: [:], width: width, height: height, fold: fold)
                XCTAssertEqual(placed, TileLayout.place(node, weights: [:], width: width, height: height), "\(width)x\(height)")
                XCTAssertEqual(placed.count, 2)
                for (i, p) in placed {
                    // Half the area each: never a sliver.
                    XCTAssertEqual(p.frame.w * p.frame.h, width * height / 2, accuracy: 0.001, "tile \(i) at \(width)x\(height)")
                    XCTAssertGreaterThanOrEqual(min(p.frame.w, p.frame.h), 279, "tile \(i) at \(width)x\(height)")
                    XCTAssertNil(p.headerGap)
                }
                XCTAssertNil(TileLayout.seat(height: height, fold: fold))
            }
        }
    }

    // The same sizes with the division ACTIVE (the part-folded Duo): each tile keeps a usable
    // side of the fold, whichever way the two are arranged.
    func testTwoTilesOnThePartFoldedDuoEachKeepAUsableSide() {
        let cases: [(Double, Double, Tiles.Rect)] = [
            (669, 559, Tiles.Rect(x: 0, y: 320, w: 669, h: 40)),
            (559, 669, Tiles.Rect(x: 320, y: 0, w: 40, h: 669)),
        ]
        for (width, height, division) in cases {
            for node in [row(2), column(2)] {
                let placed = TileLayout.place(node, weights: [:], width: width, height: height, fold: .init(frame: division, active: true))
                XCTAssertEqual(placed.count, 2)
                for (i, p) in placed {
                    XCTAssertGreaterThanOrEqual(min(p.frame.w, p.frame.h), 199, "tile \(i) at \(width)x\(height): \(p.frame)")
                }
            }
        }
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

    // What the tiles' view was really given on an iPhone Duo simulator (iOS 27.3), two tiles in a
    // row. The layout is not what squeezed the first tile there: the split view laid the list over
    // a full-width pane view, and these are the frames it answered all along.

    func testOpenUprightTheInactiveFoldAcrossIsNotLaidAround() {
        // size 669x559; division 0,320,669,40 off; occlusion 611,542,37,58 off
        let fold = TileLayout.Fold(frame: Tiles.Rect(x: 0, y: 320, w: 669, h: 40), active: false)
        let placed = TileLayout.place(row(2), weights: [:], width: 669, height: 559, fold: fold)
        XCTAssertEqual(placed[0]?.frame, Tiles.Rect(x: 0, y: 0, w: 334.5, h: 559))
        XCTAssertEqual(placed[1]?.frame, Tiles.Rect(x: 334.5, y: 0, w: 334.5, h: 559))
        XCTAssertEqual(placed, TileLayout.place(row(2), weights: [:], width: 669, height: 559))
        XCTAssertNil(TileLayout.seat(height: 559, fold: fold))
    }

    func testPartFoldedOnItsSideNoFoldIsReportedAndTheTilesAreEqual() {
        // size 371x434; occlusion 181,-10,58,37 off: the view stands beside the fold, and a
        // camera's region is no input of the layout at all.
        let placed = TileLayout.place(row(2), weights: [:], width: 371, height: 434, fold: nil)
        XCTAssertEqual(placed[0]?.frame.w ?? 0, 185.5, accuracy: 0.001)
        XCTAssertEqual(placed[1]?.frame.w ?? 0, 185.5, accuracy: 0.001)
    }

    func testAnInactiveFoldNeverMovesATileWhateverItsPlace() {
        for frame in [Tiles.Rect(x: 0, y: 320, w: 669, h: 40), Tiles.Rect(x: 10, y: 0, w: 40, h: 559), Tiles.Rect(x: 611, y: 542, w: 37, h: 58)] {
            for n in 1...4 {
                XCTAssertEqual(TileLayout.place(row(n), weights: [:], width: 669, height: 559, fold: .init(frame: frame, active: false)),
                               TileLayout.place(row(n), weights: [:], width: 669, height: 559), "\(n) tiles, \(frame)")
            }
        }
    }

    func testTheListBesideThePaneEndsAtAnActiveUprightFold() {
        // iPhone Duo part-folded on its side: the row is 867 pt, the fold at 455, 40 wide.
        let folded = TileLayout.beside(width: 867, fold: .init(frame: Tiles.Rect(x: 455, y: 0, w: 40, h: 669), active: true))
        XCTAssertEqual(folded.list, 455)
        XCTAssertEqual(folded.gap, 40)
        // Flat, the same fold is inactive: the list has its width and a rule follows.
        let flat = TileLayout.beside(width: 867, fold: .init(frame: Tiles.Rect(x: 455, y: 0, w: 40, h: 669), active: false))
        XCTAssertEqual(flat.list, 320)
        XCTAssertEqual(flat.gap, 1)
        // Upright (669 pt) the fold lies across and is no business of the row's.
        let upright = TileLayout.beside(width: 669, fold: .init(frame: Tiles.Rect(x: 0, y: 320, w: 669, h: 40), active: true))
        XCTAssertEqual(upright.list, 320)
        XCTAssertEqual(TileLayout.beside(width: 669, fold: nil).list, 320)
        // A fold too near an edge is left to the tiles.
        XCTAssertEqual(TileLayout.beside(width: 867, fold: .init(frame: Tiles.Rect(x: 100, y: 0, w: 40, h: 669), active: true)).list, 320)
    }
}
