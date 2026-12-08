import XCTest
@testable import MuxwayProtocol

final class InboxTests: XCTestCase {
    private let now: Int64 = 1_767_225_600

    private func pane(_ n: Int, _ hub: String, _ kind: String? = nil, _ at: Int64? = nil) -> Pane {
        Pane(host: "alice-laptop", address: "alice-laptop/work/0.\(n)", session: "work", windowIndex: 0, window: "w",
             paneIndex: n, paneId: "%\(n)", width: 80, height: 24, title: "", command: "bash", mode: "write",
             alias: "", activity: now, attention: kind.map { Attention(kind: $0, at: at ?? now, text: "") }, hub: hub)
    }

    private func parked(_ p: Pane, _ at: Int64) -> Pane {
        var c = p
        c.later = true
        c.laterAt = at
        return c
    }

    func testTheWaitingPanesOfEveryHubComeOldestFirst() {
        let w = Inbox.waiting([pane(1, "a"), pane(2, "a", "done", now - 5), pane(3, "b", "question", now - 60), pane(4, "b"), pane(5, "a", "idle", now - 5)])
        XCTAssertEqual(["b:alice-laptop/work/0.3", "a:alice-laptop/work/0.2", "a:alice-laptop/work/0.5"], w.map { $0.key })
        XCTAssertEqual(0, Inbox.waiting([]).count)
    }

    func testHowLongAgoInAWordOrTwo() {
        XCTAssertEqual("0s", Inbox.ago(now + 5, now: now))
        XCTAssertEqual("12s", Inbox.ago(now - 12, now: now))
        XCTAssertEqual("3m", Inbox.ago(now - 200, now: now))
        XCTAssertEqual("2h", Inbox.ago(now - 7300, now: now))
        XCTAssertEqual("1d", Inbox.ago(now - 90000, now: now))
    }

    func testParkedPanesComeAfterEveryAwakeOneOldestParkingFirstAndOldestSkipsThem() {
        let parked = parked(pane(6, "a", "done", now - 300), now - 20)
        let bare = self.parked(pane(7, "b"), now - 90)
        let rows = Inbox.waiting([parked, pane(2, "a", "done", now - 5), bare, pane(3, "b", "question", now - 60), pane(4, "b")])
        XCTAssertEqual(["b:alice-laptop/work/0.3", "a:alice-laptop/work/0.2", "a:alice-laptop/work/0.6", "b:alice-laptop/work/0.7"], rows.map { $0.key })
        XCTAssertEqual("b:alice-laptop/work/0.3", Inbox.oldest(rows)?.key)
        XCTAssertNil(Inbox.oldest([parked, bare]))
        XCTAssertNil(Inbox.oldest([]))
    }
}
