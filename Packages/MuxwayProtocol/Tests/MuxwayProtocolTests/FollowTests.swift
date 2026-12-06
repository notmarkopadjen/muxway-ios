import XCTest
@testable import MuxwayProtocol

final class FollowTests: XCTestCase {
    private func pane(_ hub: String, _ address: String, _ id: String) -> Pane {
        Pane(host: String(address.split(separator: "/")[0]), address: address, session: "work", windowIndex: 0, window: "shell",
             paneIndex: Int(address.split(separator: ".").last ?? "") ?? 0, paneId: id, width: 80, height: 24, title: "", command: "bash",
             mode: "write", alias: "", activity: 0, attention: nil, hub: hub)
    }

    private let online = { (host: String) in host == "alice-laptop" }

    func testAReadIsTheTilesWhenTheIdsMatchOrNoneIsLearntYet() {
        XCTAssertTrue(Follow.own("", read: "%3"))
        XCTAssertTrue(Follow.own("%3", read: "%3"))
        XCTAssertFalse(Follow.own("%3", read: "%4"))
        XCTAssertFalse(Follow.own("%3", read: ""))
    }

    func testAnIdOutsideTheGrammarIsNone() {
        XCTAssertEqual("%3", Follow.id("%3"))
        XCTAssertEqual("%123456", Follow.id("%123456"))
        for bad in ["", "3", "%", "%3\u{07}", "%-3", "%3 ", String(repeating: "x", count: 40), "%" + String(repeating: "9", count: 40)] {
            XCTAssertEqual("", Follow.id(bad), bad)
        }
    }

    func testAPaneListedElsewhereMovesItsTileAndOneGoneCloses() {
        // %3 at 0.0 exited: tmux renumbered %4 from 0.1 to 0.0.
        let open = ["h1:alice-laptop/work/0.0", "h1:alice-laptop/work/0.1"]
        let ids = [open[0]: "%3", open[1]: "%4"]
        let listing = [pane("h1", "alice-laptop/work/0.0", "%4")]
        let out = Follow.reconcile("h1", open: open, idOf: { ids[$0] ?? "" }, missing: [], panes: listing, hostOnline: online)
        XCTAssertEqual([open[0]], out.gone)
        XCTAssertEqual([open[1]: open[0]], out.moved)
        // Nothing changed: nothing to do.
        let same = Follow.reconcile("h1", open: open, idOf: { ids[$0] ?? "" }, missing: [],
                                    panes: [pane("h1", "alice-laptop/work/0.0", "%3"), pane("h1", "alice-laptop/work/0.1", "%4")], hostOnline: online)
        XCTAssertTrue(same.empty)
    }

    func testATileIsKeptWhileItsHostIsAwayAndGoneWhenTheHostIsThereWithoutIt() {
        let k = "h1:bob-server/ops/0.0"
        let none = Follow.reconcile("h1", open: [k], idOf: { _ in "%7" }, missing: [], panes: [], hostOnline: online)
        XCTAssertTrue(none.empty)
        // The host is online with no pane of it listed: the pane was closed or hidden.
        let up = Follow.reconcile("h1", open: [k], idOf: { _ in "%7" }, missing: [], panes: []) { _ in true }
        XCTAssertEqual([k], up.gone)
        // Another pane of the host is listed: the host is there.
        let other = Follow.reconcile("h1", open: [k], idOf: { _ in "%7" }, missing: [], panes: [pane("h1", "bob-server/ops/0.1", "%8")], hostOnline: online)
        XCTAssertEqual([k], other.gone)
        // The read found nothing at the address, whatever the hosts say.
        let missing = Follow.reconcile("h1", open: [k], idOf: { _ in "%7" }, missing: [k], panes: [], hostOnline: online)
        XCTAssertEqual([k], missing.gone)
    }

    func testATileWithoutAnIdIsLeftToItsReadsUnlessTheyFoundNothing() {
        let k = "h1:alice-laptop/work/0.0"
        XCTAssertTrue(Follow.reconcile("h1", open: [k], idOf: { _ in "" }, missing: [], panes: [], hostOnline: online).empty)
        XCTAssertEqual([k], Follow.reconcile("h1", open: [k], idOf: { _ in "" }, missing: [k], panes: [], hostOnline: online).gone)
    }

    func testAnotherHubsTilesAndPanesAreNotLookedAt() {
        let mine = "h1:alice-laptop/work/0.0"
        let theirs = "h2:alice-laptop/work/0.0"
        // The same host name on two hubs: the other hub's pane with the same id is not this tile's.
        let out = Follow.reconcile("h1", open: [mine, theirs], idOf: { _ in "%3" }, missing: [], panes: [pane("h2", "alice-laptop/work/0.5", "%3")], hostOnline: { _ in false })
        XCTAssertTrue(out.empty)
        let swap = Follow.reconcile("h2", open: [mine, theirs], idOf: { _ in "%3" }, missing: [], panes: [pane("h2", "alice-laptop/work/0.5", "%3")], hostOnline: { _ in false })
        XCTAssertEqual([theirs: "h2:alice-laptop/work/0.5"], swap.moved)
        XCTAssertTrue(swap.gone.isEmpty)
    }
}
