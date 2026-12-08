import XCTest
@testable import MuxwayProtocol

final class BesideTests: XCTestCase {
    private let a = "h:alice-laptop/work/0.0"
    private let b = "h:alice-laptop/work/0.1"
    private let c = "h:alice-laptop/work/0.2"
    private let d = "h:alice-laptop/work/1.0"
    private let e = "h:alice-laptop/work/1.1"

    func testAnOpenPartnerIsSwappedNextToTheTileOrLeftWhereItIs() {
        let open = [a, b, c, d]
        XCTAssertEqual(open, Beside.lay(open, at: a, partner: b, focusedAt: [:]))
        XCTAssertEqual(open, Beside.lay(open, at: b, partner: a, focusedAt: [:]))
        XCTAssertEqual([a, d, c, b], Beside.lay(open, at: a, partner: d, focusedAt: [:]))
        XCTAssertEqual([a, c, b, d], Beside.lay(open, at: d, partner: b, focusedAt: [:]))
        XCTAssertEqual(open, Beside.lay(open, at: a, partner: a, focusedAt: [:]))
        XCTAssertEqual(open, Beside.lay(open, at: e, partner: a, focusedAt: [:]))
    }

    func testAPartnerNotOpenComesInAfterTheTileWhileThereIsRoom() {
        XCTAssertEqual([a, e], Beside.lay([a], at: a, partner: e, focusedAt: [:]))
        XCTAssertEqual([a, e, b, c], Beside.lay([a, b, c], at: a, partner: e, focusedAt: [:]))
        XCTAssertEqual([a, b, c, e], Beside.lay([a, b, c], at: c, partner: e, focusedAt: [:]))
    }

    func testWithFourOpenThePartnerTakesThePlaceFocusedLongestAgoNeverTheTileItself() {
        let open = [a, b, c, d]
        let at: [String: Int64] = [a: 10, b: 40, c: 20, d: 30]
        XCTAssertEqual([a, b, e, d], Beside.lay(open, at: a, partner: e, focusedAt: at))
        XCTAssertEqual([e, b, c, d], Beside.lay(open, at: c, partner: e, focusedAt: at))
        // Without times the neighbour's slot gives way.
        XCTAssertEqual([a, e, c, d], Beside.lay(open, at: a, partner: e, focusedAt: [:]))
        XCTAssertEqual([a, b, e, d], Beside.lay(open, at: d, partner: e, focusedAt: [:]))
        XCTAssertEqual([a, b, e], Beside.lay([a, b, c], at: a, partner: e, focusedAt: [a: 1, b: 3, c: 2], max: 3))
    }

    func testThePartnersAreThePanesTheListingHasOnTheSameHubEachOnce() {
        func pane(_ n: Int, hub: String = "h", talk: [Talk] = []) -> Pane {
            Pane(host: "alice-laptop", address: "alice-laptop/work/0.\(n)", session: "work", windowIndex: 0, window: "w",
                 paneIndex: n, paneId: "%\(n)", width: 80, height: 24, title: "", command: "bash", mode: "write",
                 alias: "", activity: 0, attention: nil, hub: hub, talk: talk)
        }
        let talk = [
            Talk(address: "alice-laptop/work/0.1", paneId: "%1", at: 1, way: "both"), Talk(address: "alice-laptop/work/0.2", paneId: "%2", at: 1, way: "to"),
            Talk(address: "alice-laptop/work/0.1", paneId: "%1", at: 2, way: "from"), Talk(address: "alice-laptop/work/0.9", paneId: "%9", at: 1, way: "to"),
        ]
        let panes = [pane(0, talk: talk), pane(1), pane(2), pane(2, hub: "other")]
        XCTAssertEqual([pane(1), pane(2)], Beside.partners(panes[0], panes: panes))
        var none = pane(0, hub: "other", talk: talk)
        none.hub = "none"
        XCTAssertEqual([], Beside.partners(none, panes: panes))
    }

    // Not in the Kotlin, where a full view of the one tile is an exception of the runtime's: here nothing moves.
    func testAFullViewOfOneTileGivesNoPlace() {
        XCTAssertEqual([a], Beside.lay([a], at: a, partner: e, focusedAt: [:], max: 1))
    }
}
