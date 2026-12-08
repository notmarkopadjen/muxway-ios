import XCTest
@testable import MuxwayClient
import MuxwayProtocol

final class RulesTests: XCTestCase {
    private func pane(_ address: String, id: String = "%1", mode: String = "write", attention: Attention? = nil, later: Bool = false,
                      layout: String = "") -> Pane {
        let parts = address.split(separator: "/")
        let wp = parts[2].split(separator: ".")
        return Pane(host: String(parts[0]), address: address, session: String(parts[1]), windowIndex: Int(wp[0]) ?? 0, window: "w",
                    paneIndex: Int(wp[1]) ?? 0, paneId: id, width: 80, height: 24, title: "", command: "zsh", mode: mode, alias: "",
                    activity: 0, attention: attention, windowLayout: layout, later: later)
    }

    // MARK: arrangements

    func testThePresetsByCount() {
        XCTAssertEqual(Arrangement.options(2), [.row, .column])
        XCTAssertEqual(Arrangement.options(3), [.row, .column, .mainLeft, .mainTop])
        XCTAssertEqual(Arrangement.options(4), [.row, .column, .grid, .mainLeft, .mainTop])
        XCTAssertEqual(Arrangement.row.next(2), .column)
        XCTAssertEqual(Arrangement.column.next(2), .row)
        XCTAssertEqual(Arrangement.custom.next(4), .row)
        XCTAssertEqual(Arrangement.from("grid", n: 4), .grid)
        XCTAssertNil(Arrangement.from("grid", n: 2))
        XCTAssertEqual(Arrangement.from("custom", n: 2), .custom)
        XCTAssertNil(Arrangement.from("spiral", n: 4))
    }

    func testEveryPresetPlacesEveryTile() {
        for n in 1...4 {
            for a in Arrangement.options(n) {
                let tree = a.tree(n)
                XCTAssertEqual(Tiles.leaves(tree).sorted(), Array(0..<n), "\(a.word) of \(n)")
                XCTAssertTrue(n == 1 || Desks.validTree(tree, n: n), "\(a.word) of \(n)")
                let rects = Tiles.rects(tree, weights: [:])
                XCTAssertEqual(rects.values.reduce(0) { $0 + $1.w * $1.h }, 1, accuracy: 0.0001)
            }
        }
        let grid = Tiles.rects(Arrangement.grid.tree(4), weights: [:])
        XCTAssertEqual(grid[3], Tiles.Rect(x: 0.5, y: 0.5, w: 0.5, h: 0.5))
        let main = Tiles.rects(Arrangement.mainLeft.tree(3), weights: [:])
        XCTAssertEqual(main[0], Tiles.Rect(x: 0, y: 0, w: 0.5, h: 1))
    }

    // MARK: fits

    func testTilesOfOneWindowShareOneFit() {
        let open = ["h:a/work/1.0", "h:a/work/1.1", "h:a/other/1.0"]
        XCTAssertEqual(TileFit.held(open, focused: "h:a/work/1.1"), ["h:a/work/1.0"])
        XCTAssertEqual(TileFit.held(open, focused: "h:a/other/1.0"), ["h:a/work/1.1"])
        XCTAssertEqual(TileFit.held(["h:a/work/1.0"], focused: "h:a/work/1.0"), [])
        XCTAssertEqual(TileFit.windowOf("h:a/my.session/12.3"), "h:a/my.session/12")
    }

    func testAWindowFitsAsOneOnlyWhenEveryPaneOfItIsOpen() {
        let panes = [pane("a/work/1.0", id: "%1"), pane("a/work/1.1", id: "%2"), pane("a/work/2.0", id: "%3")]
        XCTAssertEqual(TileFit.oneWindow(["a/work/1.1", "a/work/1.0"], panes: panes), ["%2", "%1"])
        XCTAssertNil(TileFit.oneWindow(["a/work/1.0"], panes: panes))
        XCTAssertNil(TileFit.oneWindow(["a/work/1.0", "a/work/2.0"], panes: panes))
        XCTAssertNil(TileFit.oneWindow(["a/work/1.0", "a/work/1.1"], panes: [pane("a/work/1.0", id: ""), pane("a/work/1.1", id: "%2")]))
        XCTAssertTrue(TileFit.movable(["a/work/1.0", "a/work/1.1"], panes: panes))
        XCTAssertFalse(TileFit.movable(["a/work/1.0"], panes: [pane("a/work/1.0", mode: "read")]))
    }

    func testHeldSizeFollowsTheHostsWordThenTheSizes() {
        XCTAssertTrue(TileFit.heldSize(shared: true, said: false, windowFit: false, expected: nil, width: 80, height: 24, fitKey: "80x24"))
        XCTAssertTrue(TileFit.heldSize(shared: false, said: true, windowFit: false, expected: nil, width: 80, height: 24, fitKey: "80x24"))
        XCTAssertFalse(TileFit.heldSize(shared: false, said: false, windowFit: false, expected: nil, width: 80, height: 24, fitKey: "80x24 window zoom"))
        XCTAssertTrue(TileFit.heldSize(shared: false, said: false, windowFit: false, expected: nil, width: 120, height: 24, fitKey: "80x24 window"))
        XCTAssertFalse(TileFit.heldSize(shared: false, said: false, windowFit: false, expected: nil, width: 120, height: 24, fitKey: ""))
        XCTAssertTrue(TileFit.heldSize(shared: false, said: false, windowFit: true, expected: .init(cols: 40, rows: 24), width: 41, height: 24, fitKey: ""))
        XCTAssertFalse(TileFit.heldSize(shared: false, said: false, windowFit: true, expected: nil, width: 41, height: 24, fitKey: ""))
    }

    func testWhoHoldsATilesSize() {
        let other = SizedBy(token: "laptop", client: "web", at: 1, mine: false)
        let mine = SizedBy(token: "phone", client: "iPhone", at: 1, mine: true)
        XCTAssertEqual(Held.of(heldSize: false, sized: other, label: "iPhone"), .none)
        XCTAssertEqual(Held.of(heldSize: true, sized: nil, label: "iPhone"), .host)
        XCTAssertEqual(Held.of(heldSize: true, sized: mine, label: "iPhone"), .host)
        XCTAssertEqual(Held.of(heldSize: true, sized: mine, label: "iPad"), .other(token: "phone", client: "iPhone"))
        XCTAssertEqual(Held.of(heldSize: true, sized: other, label: "iPhone").words, "held by laptop · web")
        XCTAssertEqual(Held.other(token: "laptop", client: "").words, "held by laptop")
        XCTAssertEqual(Held.host.words, "held")
        XCTAssertTrue(Refit.wanted(.other(token: "t", client: ""), lastAt: 0, now: 2_000))
        XCTAssertFalse(Refit.wanted(.other(token: "t", client: ""), lastAt: 1_000, now: 2_000))
        XCTAssertFalse(Refit.wanted(.host, lastAt: 0, now: 99_000))
    }

    func testAZoomOutOpensWhereItCameFromElseTheWindow() {
        let panes = [pane("a/work/1.0"), pane("a/work/1.1", id: "%2"), pane("a/work/1.2", id: "%3", later: true), pane("a/other/1.0", id: "%4")]
        XCTAssertEqual(TileFit.zoomOut("a/work/1.0", saved: ["a/work/1.0", "a/other/1.0"], panes: panes, max: 4), ["a/work/1.0", "a/other/1.0"])
        XCTAssertEqual(TileFit.zoomOut("a/work/1.0", saved: nil, panes: panes, max: 4), ["a/work/1.0", "a/work/1.1"])
        XCTAssertNil(TileFit.zoomOut("a/other/1.0", saved: nil, panes: panes, max: 4))
        XCTAssertEqual(TileFit.zoomOut("a/work/1.0", saved: ["a/work/1.0", "a/work/1.2"], panes: panes, max: 4), ["a/work/1.0", "a/work/1.1"])
    }

    func testAScaledTileNeverAsksForTheColumnsItWasScaledTo() {
        let own = TileScale.of(fitting: true, held: false, reflow: false, text: 12, fit: 7, zoom: 1)
        XCTAssertEqual(own, .init(draw: 12, cell: 12, paneCols: false))
        let held = TileScale.of(fitting: true, held: true, reflow: false, text: 12, fit: 7, zoom: 1)
        XCTAssertEqual(held, .init(draw: 7, cell: 12, paneCols: true))
        let reflowed = TileScale.of(fitting: false, held: false, reflow: true, text: 12, fit: 7, zoom: 1.5)
        XCTAssertEqual(reflowed, .init(draw: 18, cell: 18, paneCols: false))
        XCTAssertEqual(TileScale.of(fitting: false, held: false, reflow: false, text: 12, fit: 0.5, zoom: 1).draw, 2)
    }

    // MARK: notifications

    func testOneNoticePerWaitingPaneAndNoneForAParkedOne() {
        let q = Attention(kind: "question", at: 10, text: "Run the migration?", choices: ["yes", "no"])
        let panes = [
            pane("a/work/1.0", attention: q),
            pane("a/work/1.1", id: "%2", mode: "read", attention: q),
            pane("a/work/1.2", id: "%3", attention: Attention(kind: "idle", at: 5, text: "", choices: ["a", "b"])),
            pane("a/work/1.3", id: "%4", attention: q, later: true),
            pane("a/work/1.4", id: "%5"),
        ]
        let quiet = Notices.of(panes, withText: false)
        XCTAssertEqual(quiet.map(\.key), ["a/work/1.2", "a/work/1.0", "a/work/1.1"])
        let asked = quiet.first { $0.key == "a/work/1.0" }
        XCTAssertEqual(asked?.choices, ["yes", "no"])
        XCTAssertEqual(asked?.body, "a/work/1.0", "no pane text unless the owner asked for it")
        XCTAssertEqual(asked?.title, "? question · zsh")
        XCTAssertEqual(quiet.first { $0.key == "a/work/1.1" }?.choices, [], "a read-only pane offers no answers")
        XCTAssertEqual(quiet.first { $0.key == "a/work/1.2" }?.choices, [], "only a question has answers")
        XCTAssertEqual(Notices.of(panes, withText: true).first { $0.key == "a/work/1.0" }?.body, "Run the migration?")
    }

    func testAChoiceListBeyondTheLimitsDrawsNoButton() {
        let many = Attention(kind: "question", at: 1, text: "", choices: (0..<9).map { "c\($0)" })
        let odd = Attention(kind: "question", at: 1, text: "", choices: ["yes", "y|n"])
        XCTAssertEqual(Notices.of([pane("a/work/1.0", attention: many)], withText: false)[0].choices, [])
        XCTAssertEqual(Notices.of([pane("a/work/1.0", attention: odd)], withText: false)[0].choices, [])
    }

    func testOnlyWhatChangedIsPostedAndWhatLeftIsRemoved() {
        let a = Notice(key: "a", kind: "question", title: "t", body: "b", choices: ["yes", "no"], at: 1)
        let b = Notice(key: "b", kind: "idle", title: "t", body: "b", choices: [], at: 2)
        var plan = Notices.plan(shown: [:], now: [a, b])
        XCTAssertEqual(plan.post, [a, b])
        XCTAssertEqual(plan.remove, [])
        plan = Notices.plan(shown: ["a": a.stamp, "b": b.stamp], now: [a])
        XCTAssertEqual(plan.post, [])
        XCTAssertEqual(plan.remove, ["b"])
        var again = a
        again.at = 9
        plan = Notices.plan(shown: ["a": a.stamp], now: [again])
        XCTAssertEqual(plan.post, [again], "a pane that waits again is told again")
        XCTAssertNotEqual(Notices.category(["yes", "no"]), Notices.category(["yes", "n", "o"]))
        XCTAssertEqual(Notices.category([]), Notices.plain)
    }
}
