import XCTest
@testable import MuxwayProtocol

final class FeedTests: XCTestCase {
    private func pane(_ address: String, _ id: String, _ hub: String, alias: String = "", title: String = "") -> Pane {
        Pane(host: "alice-laptop", address: address, session: "work", windowIndex: 0, window: "shell", paneIndex: 0, paneId: id,
             width: 80, height: 24, title: title, command: "bash", mode: "write", alias: alias, activity: 0, attention: nil, hub: hub)
    }

    private let a1 = TalkEntry(seq: 1, at: 100, actor: "t", from: nil, to: End(host: "alice-laptop", address: "alice-laptop/work/0.0", paneId: "%1"),
                               kind: "mail", bytes: 2, text: "hi", id: 1, hub: "a")
    private let a2 = TalkEntry(seq: 2, at: 300, actor: "t", from: End(host: "alice-laptop", address: "alice-laptop/work/0.1", paneId: "%2"),
                               to: End(host: "alice-laptop", address: "alice-laptop/work/0.0", paneId: "%1"), kind: "key", bytes: 5, text: "Enter", hub: "a")
    private let b1 = TalkEntry(seq: 1, at: 200, actor: "t", from: End(host: "bob-server", address: "bob-server/ops/0.0", paneId: "%1"),
                               to: End(host: "bob-server", address: "bob-server/ops/0.1", paneId: "%2"), kind: "text", bytes: 4, text: "make", hub: "b")

    func testEveryHubsEntriesMergeByTime() {
        XCTAssertEqual([a1, b1, a2], Feed.merge([[a1, a2], [b1]]))
    }

    func testTheUnseenCountIsPerHubAndSeenMovesTheMarks() {
        let all = [a1, a2, b1]
        XCTAssertEqual(3, Feed.unseen(all, seen: [:]))
        XCTAssertEqual(1, Feed.unseen(all, seen: ["a": 1, "b": 1]))
        let seen = Feed.seen(all, seen: ["a": 5])
        XCTAssertEqual(["a": 5, "b": 1], seen)
        XCTAssertEqual(0, Feed.unseen(all, seen: seen))
    }

    func testARowNamesPanesAsTheirTabsDoByAddressThenByIdThenByTheBareAddress() {
        let panes = [pane("alice-laptop/work/0.0", "%1", "a", alias: "review"), pane("alice-laptop/work/1.0", "%2", "a"), pane("alice-laptop/work/0.0", "%9", "b")]
        XCTAssertEqual("review", Feed.nameOf(panes, hub: "a", address: "alice-laptop/work/0.0", paneId: "%1"))
        // The pane moved since the entry was made: its id finds it on the same host.
        XCTAssertEqual("bash", Feed.nameOf(panes, hub: "a", address: "alice-laptop/work/0.1", paneId: "%2"))
        XCTAssertEqual("work/0.1", Feed.nameOf(panes, hub: "a", address: "alice-laptop/work/0.1", paneId: "%7"))
        XCTAssertEqual("work/0.1", Feed.nameOf(panes, hub: "a", address: "alice-laptop/work/0.1"))
        // Another hub's pane with the same address is another pane.
        XCTAssertEqual("bash", Feed.nameOf(panes, hub: "b", address: "alice-laptop/work/0.0"))
    }

    func testARowLaysBothPanesBesideOrTheOneAClientWroteToAndSaysTheKindOfAKey() {
        XCTAssertEqual(["alice-laptop/work/0.0"], Feed.panesOf(a1))
        XCTAssertEqual(["alice-laptop/work/0.1", "alice-laptop/work/0.0"], Feed.panesOf(a2))
        XCTAssertEqual("hi", Feed.excerpt(a1))
        XCTAssertEqual("key: Enter", Feed.excerpt(a2))
        XCTAssertEqual("make", Feed.excerpt(b1))
    }

    // Not in the Kotlin, which leaves `shown` untested: the cut and its ellipsis.
    func testALongExcerptIsCutToWhatARowShows() {
        var long = a1
        long.text = String(repeating: "x", count: 200)
        XCTAssertEqual(long.text, Feed.shown(long))
        long.text = String(repeating: "x", count: 201)
        XCTAssertEqual(String(repeating: "x", count: 199) + "…", Feed.shown(long))
    }
}
