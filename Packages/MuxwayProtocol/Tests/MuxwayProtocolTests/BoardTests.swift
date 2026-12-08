import XCTest
@testable import MuxwayProtocol

final class BoardTests: XCTestCase {
    private let now: Int64 = 1_767_225_600

    private func pane(_ n: Int, title: String? = nil, kind: String? = nil, at: Int64? = nil, mail: Mail? = nil) -> Pane {
        Pane(
            host: "alice-laptop", address: "alice-laptop/work/0.\(n)", session: "work", windowIndex: 0, window: "claude",
            paneIndex: n, paneId: "%\(n)", width: 96, height: 28, title: title ?? "✳ pane \(n)", command: "claude", mode: "write",
            alias: "", activity: now, attention: kind.map { Attention(kind: $0, at: at ?? now, text: "deploy to staging?") }, mail: mail
        )
    }

    func testTheMailCountTravelsAndIsClamped() {
        let b = rank([pane(1, mail: Mail(unread: 2, at: now)), pane(2)])
        XCTAssertEqual(b.rows.map { $0.mail }, [2, 0])
        XCTAssertEqual(b.rows[0].named, "pane 1 ✉ 2")
        XCTAssertEqual(b.rows[1].named, "pane 2")
        let back = Board.parse(b.json())
        XCTAssertEqual(back.rows.map { $0.mail }, [2, 0])
        XCTAssertFalse(b.json().contains("\"mail\":0"))
        let huge = Board.parse(#"{"v":1,"at":\#(now),"live":true,"rows":[{"address":"alice-laptop/work/0.1","name":"a","state":0,"kind":"","at":0,"text":"","mail":1000000},{"address":"alice-laptop/work/0.2","name":"b","state":0,"kind":"","at":0,"text":"","mail":-4}]}"#)
        XCTAssertEqual(huge.rows.map { $0.mail }, [Board.maxMail, 0])
    }

    private func rank(_ panes: [Pane], working: Set<String> = [], withText: Bool = false) -> Board {
        Board.rank(panes, at: now, withText: withText) { Lens.status($0, lastKind: working.contains($0.address) ? "working" : nil, changed: false) }
    }

    func testWaitingComesFirstOldestOnTopThenWorkingThenQuiet() {
        let b = rank(
            [pane(1), pane(2, kind: "done", at: now - 5), pane(3), pane(4, kind: "question", at: now - 60), pane(5)],
            working: ["alice-laptop/work/0.5"]
        )
        XCTAssertEqual(b.rows.map { $0.name }, ["pane 4", "pane 2", "pane 5", "pane 1", "pane 3"])
        XCTAssertEqual(b.rows.map { $0.state }, [Board.waiting, Board.waiting, Board.working, Board.quiet, Board.quiet])
        XCTAssertEqual(b.rows[0].kind, "question")
        XCTAssertEqual(b.rows[0].glyph, "?")
        XCTAssertEqual(b.rows[2].glyph, "⟳")
        XCTAssertEqual(b.waiting, 2)
        XCTAssertTrue(b.live)
    }

    func testFourRowsShowAllOrThreeAndACount() {
        let four = rank((1...4).map { pane($0) })
        XCTAssertEqual(four.shown(4).count, 4)
        XCTAssertEqual(four.hidden(4), 0)
        let six = rank((1...6).map { pane($0) })
        XCTAssertEqual(six.shown(4).count, 3)
        XCTAssertEqual(six.hidden(4), 3)
        XCTAssertEqual(Board.empty.shown(4).count, 0)
    }

    func testTextTravelsOnlyWhenAskedAndOnlyForWaitingPanes() {
        let panes = [pane(1, kind: "question"), pane(2)]
        XCTAssertEqual(rank(panes).rows[0].text, "")
        let with = rank(panes, withText: true)
        XCTAssertEqual(with.rows[0].text, "deploy to staging?")
        XCTAssertEqual(with.rows[1].text, "")
    }

    func testAQuestionsChoicesRideOnItsRowAndOnlyWhileItWaits() {
        var asked = pane(1, kind: "question")
        asked.attention?.choices = ["yes", "no"]
        let b = rank([asked, pane(2)], withText: true)
        XCTAssertEqual(b.rows[0].choices, ["yes", "no"])
        XCTAssertEqual(b.rows[1].choices, [])
        XCTAssertEqual(Board.parse(b.json()), b)
        let hostile = Board.parse(#"{"v":1,"at":1,"live":true,"rows":[{"address":"alice-laptop/work/0.1","name":"x","state":2,"kind":"question","at":1,"text":"","choices":["a|b","c"]}]}"#)
        XCTAssertEqual(hostile.rows.count, 1)
        XCTAssertEqual(hostile.rows.first?.choices, [])
    }

    func testJsonRoundTrip() {
        let b = rank([pane(1, kind: "permission"), pane(2)], working: ["alice-laptop/work/0.2"], withText: true)
        XCTAssertEqual(Board.parse(b.json()), b)
    }

    func testStaleWhenOldOrStoppedOrFromTheFuture() {
        let b = rank([pane(1)])
        XCTAssertFalse(b.stale(now + 10))
        XCTAssertTrue(b.stale(now + Board.staleSeconds + 1))
        var stopped = b
        stopped.live = false
        XCTAssertTrue(stopped.stale(now + 10))
        XCTAssertTrue(b.stale(now - 3600))
        XCTAssertTrue(Board.empty.stale(now))
    }

    func testHostileJsonIsCappedCleanedOrEmpty() {
        XCTAssertEqual(Board.parse(nil), Board.empty)
        XCTAssertEqual(Board.parse("not json"), Board.empty)
        XCTAssertEqual(Board.parse("[1,2,3]"), Board.empty)
        XCTAssertEqual(Board.parse(String(repeating: "x", count: 2 << 20)), Board.empty)
        XCTAssertEqual(Board.parse(#"{"rows": "nope", "at": "soon"}"#).rows.count, 0)
        var many = #"{"at": 1, "live": true, "rows": ["#
        for i in 0..<10_000 {
            if i > 0 { many += "," }
            many += #"{"address": "alice-laptop/work/0.\#(i)", "name": "n", "state": 7}"#
        }
        many += "]}"
        let b = Board.parse(many)
        XCTAssertEqual(b.rows.count, Board.maxRows)
        XCTAssertEqual(b.rows.first?.state, Board.waiting)
        let nasty = Board.parse(
            #"""
            {"at": 1, "live": true, "rows": [
                {"address": "alice-laptop/work/0.0", "name": "a\u001b[31mb\u0007c\u0000d", "state": -3, "kind": "\#(String(repeating: "k", count: 500))", "text": 5},
                {"address": "../../etc/passwd", "name": "x"},
                {"address": "alice-laptop/@build", "name": "ok"},
                "junk", 42]}
            """#
        )
        XCTAssertEqual(nasty.rows.count, 2)
        guard nasty.rows.count == 2 else { return }
        XCTAssertEqual(nasty.rows[0].name, "abcd")
        XCTAssertEqual(nasty.rows[0].state, Board.quiet)
        XCTAssertEqual(nasty.rows[0].kind.utf16.count, 200)
        XCTAssertEqual(nasty.rows[0].text, "5")
        XCTAssertEqual(nasty.rows[1].address, "alice-laptop/@build")
    }

    func testTheBoardCarriesNoHubOrToken() {
        let json = rank([pane(1, kind: "question")], withText: true).json()
        for key in ["token", "hub", "mxt_", "http"] { XCTAssertFalse(json.contains(key), key) }
    }

    func testAddressesFollowTheProtocolsGrammar() {
        for ok in ["alice-laptop/work/0.0", "alice-laptop/work/logs.12", "alice-laptop/@build", "h/s/w.1", "a/b.c_d-e/f.g.9"] { XCTAssertTrue(Address.valid(ok), ok) }
        for bad in ["", "alice-laptop", "alice-laptop/work", "alice-laptop/work/0", "Alice/work/0.0", "alice-laptop/work/0.0/x",
                    "alice-laptop/@Build", "alice-laptop/@", "alice/work/0.0?token=x", "alice/wo rk/0.0", "a/b/c.\u{0}", String(repeating: "a", count: 40) + "/b/c.0", "alice//0.0"] {
            XCTAssertFalse(Address.valid(bad), bad)
        }
    }

    func testAParkedPaneIsAQuietRowWithTheMarkAndNothingOfItsQuestion() {
        var later = pane(1, kind: "question", at: now - 60)
        later.later = true
        later.laterAt = now - 30
        let b = rank([later, pane(2, kind: "done", at: now - 5)], withText: true)
        XCTAssertEqual(b.rows.map { $0.name }, ["pane 2", "pane 1"])
        let parked = b.rows[1]
        XCTAssertEqual(parked.state, Board.quiet)
        XCTAssertTrue(parked.later)
        XCTAssertEqual(parked.status, Lens.Status.later)
        XCTAssertEqual(parked.glyph, "☾")
        XCTAssertEqual(parked.word, "later")
        XCTAssertEqual(parked.kind, "")
        XCTAssertEqual(parked.text, "")
        XCTAssertEqual(parked.choices.count, 0)
        XCTAssertEqual(b.waiting, 1)
        XCTAssertEqual(Board.parse(b.json()), b)
        XCTAssertTrue(b.json().contains("\"later\":true"))
        XCTAssertFalse(b.json().contains("\"later\":false"))
    }
}
