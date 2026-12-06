import XCTest
@testable import MuxwayProtocol

final class GroupsTests: XCTestCase {
    private let now: Int64 = 1_767_225_600

    private func pane(_ n: Int, hub: String = "a", host: String = "alice-laptop", talk: [Talk] = [], mail: Mail? = nil) -> Pane {
        Pane(host: host, address: "\(host)/work/0.\(n)", session: "work", windowIndex: 0, window: "w",
             paneIndex: n, paneId: "%\(n)", width: 80, height: 24, title: "", command: "bash", mode: "write",
             alias: "", activity: now, attention: nil, hub: hub, talk: talk, mail: mail)
    }

    private func to(_ host: String, _ n: Int, _ way: String = "to") -> Talk {
        Talk(address: "\(host)/work/0.\(n)", paneId: "%\(n)", at: now, way: way)
    }

    func testPartnersOfPartnersFormOneGroupNumberedByTheFirstMember() {
        let panes = [pane(1, talk: [to("alice-laptop", 2)]), pane(2, talk: [to("alice-laptop", 1, "from"), to("alice-laptop", 3)]), pane(3), pane(4)]
        let g = Groups.of(panes)
        XCTAssertEqual(1, g["a:alice-laptop/work/0.1"])
        XCTAssertEqual(1, g["a:alice-laptop/work/0.2"])
        XCTAssertEqual(1, g["a:alice-laptop/work/0.3"])
        XCTAssertNil(g["a:alice-laptop/work/0.4"])
    }

    func testAPaneWhosePartnersAreOutOfTheListingFormsNoGroup() {
        let g = Groups.of([pane(1, talk: [to("bob-desktop", 7)]), pane(2)])
        XCTAssertTrue(g.isEmpty)
    }

    func testTwoHubsNeverJoin() {
        let panes = [
            pane(1, hub: "a", talk: [to("alice-laptop", 2)]), pane(2, hub: "a"),
            pane(1, hub: "b", talk: [to("alice-laptop", 2)]), pane(2, hub: "b"),
        ]
        let g = Groups.of(panes)
        XCTAssertEqual(1, g["a:alice-laptop/work/0.1"])
        XCTAssertEqual(1, g["a:alice-laptop/work/0.2"])
        XCTAssertEqual(2, g["b:alice-laptop/work/0.1"])
        XCTAssertEqual(2, g["b:alice-laptop/work/0.2"])
    }

    func testAGroupAcrossHostsIsOneGroup() {
        let g = Groups.of([pane(1, talk: [to("bob-desktop", 1)]), pane(2), pane(1, host: "bob-desktop", talk: [to("alice-laptop", 1, "from")])])
        XCTAssertEqual(1, g["a:alice-laptop/work/0.1"])
        XCTAssertEqual(1, g["a:bob-desktop/work/0.1"])
        XCTAssertNil(g["a:alice-laptop/work/0.2"])
    }

    func testPullTogetherKeepsTheFirstMembersPlaceAndRunsCutTheRest() {
        let panes = [pane(1, talk: [to("alice-laptop", 3)]), pane(2), pane(3), pane(4, talk: [to("alice-laptop", 5)]), pane(5)]
        let g = Groups.of(panes)
        let pulled = Groups.pullTogether(panes, groups: g) { $0.key }
        XCTAssertEqual([1, 3, 2, 4, 5], pulled.map { $0.paneIndex })
        let runs = Groups.runs(pulled, groups: g) { $0.key }
        XCTAssertEqual([1, nil, 2], runs.map { $0.group })
        XCTAssertEqual([[1, 3], [2], [4, 5]], runs.map { r in r.rows.map { $0.paneIndex } })
    }

    func testTheListingsTalkAndMailAreReadWithinBounds() throws {
        let many = (0..<70).map { #"{"address":"alice-laptop/work/1.\#($0)","pane_id":"%\#($0)","at":1,"way":"to"}"# }.joined(separator: ",")
        let listed = try Json.panes(#"""
            {"panes":[{"session":"work","talk":[
            {"address":"bob-desktop/work/0.0","pane_id":"%5","at":1767225600,"way":"both"},
            {"address":"not an address","pane_id":"%6","at":1,"way":"to"},
            {"address":"bob-desktop/work/0.1","pane_id":"%7","at":1,"way":"sideways"},
            \#(many)],"mail":{"unread":2,"at":1767225600}}]}
            """#)
        XCTAssertEqual(1, listed.count)
        let p = try XCTUnwrap(listed.first)
        XCTAssertEqual(Groups.maxPartners, p.talk.count)
        XCTAssertEqual(Talk(address: "bob-desktop/work/0.0", paneId: "%5", at: 1767225600, way: "both"), p.talk[0])
        XCTAssertEqual("alice-laptop/work/1.0", p.talk[1].address)
        XCTAssertEqual(Mail(unread: 2, at: 1767225600), p.mail)
        let none = try XCTUnwrap(try Json.panes(#"{"panes":[{"session":"work","mail":{"unread":0}}]}"#).first)
        XCTAssertTrue(none.talk.isEmpty)
        XCTAssertNil(none.mail)
        XCTAssertNil(try XCTUnwrap(try Json.panes(#"{"panes":[{"session":"work","mail":{"unread":-3}}]}"#).first).mail)
        XCTAssertNil(try XCTUnwrap(try Json.panes(#"{"panes":[{"session":"work"}]}"#).first).mail)
    }

    func testTheStripKeepsAParkedTabAfterEveryOtherAndOutsideItsGroupsFrame() {
        let panes = [pane(1, talk: [to("alice-laptop", 3)]), pane(2), pane(3, talk: [to("alice-laptop", 1, "from")]), pane(4)]
        let groups = Groups.of(panes)
        let parked: Set<String> = ["a:alice-laptop/work/0.1", "a:alice-laptop/work/0.4"]
        let runs = Groups.strip(panes, groups: groups, key: { $0.key }) { parked.contains($0.key) }
        XCTAssertEqual([["a:alice-laptop/work/0.2"], ["a:alice-laptop/work/0.3"], ["a:alice-laptop/work/0.1"], ["a:alice-laptop/work/0.4"]], runs.map { r in r.rows.map { $0.key } })
        XCTAssertEqual([nil, 1, nil, nil], runs.map { $0.group })
        let awake = Groups.strip(panes, groups: groups, key: { $0.key }) { _ in false }
        XCTAssertEqual([["a:alice-laptop/work/0.1", "a:alice-laptop/work/0.3"], ["a:alice-laptop/work/0.2"], ["a:alice-laptop/work/0.4"]], awake.map { r in r.rows.map { $0.key } })
    }
}
