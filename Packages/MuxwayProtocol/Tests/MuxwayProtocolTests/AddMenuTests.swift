import XCTest
@testable import MuxwayProtocol

final class AddMenuTests: XCTestCase {
    private func pane(_ hub: String, _ host: String, _ session: String, _ n: Int, mode: String = "write", title: String = "") -> Pane {
        Pane(host: host, address: "\(host)/\(session)/0.\(n)", session: session, windowIndex: 0, window: "w",
             paneIndex: n, paneId: "%\(n)", width: 80, height: 24, title: title, command: "bash", mode: mode,
             alias: "", activity: 0, attention: nil, hub: hub)
    }

    private var a0: Pane { pane("home", "alice-laptop", "work", 0, title: "build") }
    private var a1: Pane { pane("home", "alice-laptop", "work", 1) }
    private var a2: Pane { pane("home", "alice-laptop", "logs", 0) }
    private var b0: Pane { pane("work", "bob-server", "ops", 0, mode: "read") }
    private var panes: [Pane] { [a0, a1, a2, b0] }
    private let hosts = [Host(name: "alice-laptop", online: true, sessions: true, hub: "home"), Host(name: "bob-server", online: true, hub: "work")]

    private struct Listed: Equatable {
        let key: String
        let minimised: Bool
    }

    private func items(_ rows: [AddMenu.Row]) -> [Listed] {
        rows.compactMap { if case .item(let pane, let minimised) = $0 { return Listed(key: pane.key, minimised: minimised) } else { return nil } }
    }

    func testNewPaneAndSessionLeadThenTheRestByHubHostAndSession() {
        let rows = AddMenu.rows(panes, hosts: hosts, open: [a0.key], minimised: [], focused: a0.key) { "hub-\($0)" }
        XCTAssertEqual(AddMenu.Row.newPane(pane: a0), rows[0])
        XCTAssertEqual(AddMenu.Row.newSession(hub: "home", host: "alice-laptop"), rows[1])
        XCTAssertEqual(AddMenu.Row.rule, rows[2])
        XCTAssertEqual(AddMenu.Row.heading(text: "hub-home · alice-laptop · work"), rows[3])
        XCTAssertEqual(AddMenu.Row.item(pane: a1, minimised: false), rows[4])
        XCTAssertEqual(AddMenu.Row.heading(text: "hub-home · alice-laptop · logs"), rows[5])
        XCTAssertEqual(AddMenu.Row.item(pane: a2, minimised: false), rows[6])
        XCTAssertEqual(AddMenu.Row.heading(text: "hub-work · bob-server · ops"), rows[7])
        XCTAssertEqual(AddMenu.Row.item(pane: b0, minimised: false), rows[8])
        XCTAssertEqual(9, rows.count)
    }

    func testOneHubNeedsNoHubInTheHeadings() {
        let one = panes.filter { $0.hub == "home" }
        let rows = AddMenu.rows(one, hosts: hosts, open: [a0.key], minimised: [], focused: a0.key)
        XCTAssertEqual(AddMenu.Row.heading(text: "alice-laptop · work"), rows[3])
    }

    func testMinimisedComeFirstAndOpenOnesAreLeftOut() {
        let rows = AddMenu.rows(panes, hosts: hosts, open: [a0.key, a1.key], minimised: [b0.key], focused: a1.key)
        XCTAssertEqual([Listed(key: b0.key, minimised: true), Listed(key: a2.key, minimised: false)], items(rows))
        XCTAssertEqual(2, rows.filter { $0 == .rule }.count)
    }

    func testWhatTheTokenOrHostRefusesIsDimmedWithTheReason() {
        let rows = AddMenu.rows(panes, hosts: hosts, open: [b0.key], minimised: [], focused: b0.key)
        XCTAssertEqual(AddMenu.Row.newPane(pane: b0, reason: "read only"), rows[0])
        XCTAssertEqual(AddMenu.Row.newSession(hub: "work", host: "bob-server", reason: "no sessions here"), rows[1])
        XCTAssertEqual(AddMenu.Row.newPane(pane: a0, reason: nil), AddMenu.rows(panes, hosts: hosts, open: [a0.key], minimised: [], focused: a0.key)[0])
    }

    func testFourOpenSaysAPickReplacesTheFocused() {
        let four = [a0.key, a1.key, a2.key, b0.key]
        let more = pane("home", "alice-laptop", "work", 7)
        let rows = AddMenu.rows(panes + [more], hosts: hosts, open: four, minimised: [], focused: a0.key)
        XCTAssertTrue(rows.contains(.heading(text: "four open: a pick replaces bash · build")))
        XCTAssertEqual([Listed(key: more.key, minimised: false)], items(rows))
        // A minimised pane is parked, not open: three tiles and one below are three.
        let three = AddMenu.rows(panes + [more], hosts: hosts, open: Array(four.prefix(3)), minimised: [b0.key], focused: a0.key)
        XCTAssertFalse(three.contains { if case .heading(let text) = $0 { return text.hasPrefix("four") } else { return false } })
        XCTAssertEqual([Listed(key: b0.key, minimised: true), Listed(key: more.key, minimised: false)], items(three))
    }

    func testNothingToAddIsEmptyButForTheTwoHeads() {
        let rows = AddMenu.rows([a0], hosts: hosts, open: [a0.key], minimised: [], focused: a0.key)
        XCTAssertEqual(2, rows.count)
        XCTAssertTrue(items(rows).isEmpty)
    }
}
