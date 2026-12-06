import XCTest
@testable import MuxwayProtocol

final class SpeechTests: XCTestCase {
    private let now: Int64 = 1_767_225_600
    private let all = Set(Speech.kinds)

    private func row(_ n: Int, kind: String = "question", name: String = "deploy", text: String = "deploy to staging?", at: Int64? = nil,
                     choices: [String] = [], later: Bool = false, hub: String = "") -> Row {
        Row(address: Keys.make(hub, "alice-laptop/work/0.\(n)"), name: name, state: later ? Board.quiet : Board.waiting, kind: kind, at: at ?? now,
            text: text, choices: choices, later: later)
    }

    private func board(_ rows: Row...) -> Board { Board(rows: rows, at: now, live: true) }

    private func say(_ rows: Row..., seen: [String: Speech.Seen] = [:], kinds: Set<String> = Speech.defaultKinds, withText: Bool = true) -> Speech.Turn {
        Speech.next(seen, board: Board(rows: rows, at: now, live: true), kinds: kinds, withText: withText)
    }

    private func say(_ rows: [Row]) -> Speech.Turn {
        Speech.next([:], board: Board(rows: rows, at: now, live: true), kinds: Speech.defaultKinds, withText: true)
    }

    /// A letter or a digit as the other clients' runtime reads one code unit.
    private func letterOrDigit(_ c: Unicode.Scalar) -> Bool {
        if c.value > 0xffff { return false }
        switch c.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber: return true
        default: return false
        }
    }

    // Security first: what the hub sends is bounded and reduced before an engine gets it.

    func testAHostileNameAndTextBecomePlainWords() {
        let name = "de\u{1b}[31mploy\u{07}\u{00} \u{202E}evil\u{2066} ┌─┐ <speak>"
        let text = "<break time=\"10s\"/> run\r\n/etc/passwd \u{9b} now & then \u{200F}"
        let line = Speech.line(row(1, kind: "permission", name: name, text: text), withText: true)
        XCTAssertEqual(line, "deploy evil speak wants a permission: break time 10s run etc passwd now then.")
        for c in line.unicodeScalars {
            XCTAssertTrue(letterOrDigit(c) || c == " " || ".,?!':;-()%+".unicodeScalars.contains(c), "only plain characters: \(c.value)")
        }
    }

    func testALineIsBounded() {
        let line = Speech.line(row(1, name: String(repeating: "n", count: 500), text: String(repeating: "word ", count: 2000), choices: (1...9).map { "c\($0)" }), withText: true)
        XCTAssertTrue(line.utf16.count <= Speech.maxName + Speech.maxText + 12)
        XCTAssertFalse(line.contains("c9"), "nine choices are no list the hub allows")
        let piped = Speech.line(row(1, choices: ["yes", "no|maybe"]), withText: true)
        XCTAssertEqual(piped, "deploy asks: deploy to staging?")
        XCTAssertEqual(String(Speech.plain("\u{1b}]0;" + String(repeating: "x", count: 100_000), max: 40).prefix(0)), "")
        XCTAssertTrue(Speech.plain(String(repeating: "é", count: 100_000), max: 40).utf16.count <= 40)
    }

    func testFiftyPanesAtOnceAreFourLinesAndACount() {
        let rows = (1...50).map { row($0, name: "pane \($0)", at: now + Int64($0)) }
        let turn = Speech.next([:], board: Board(rows: rows, at: now, live: true), kinds: all, withText: true)
        XCTAssertEqual(turn.lines.count, 5)
        guard turn.lines.count == 5 else { return }
        XCTAssertTrue(turn.lines[0].hasPrefix("pane 1 asks"))
        XCTAssertTrue(turn.lines[3].hasPrefix("pane 4 asks"))
        XCTAssertEqual(turn.lines[4], "And 46 more wait.")
        XCTAssertEqual(turn.seen.count, 50)
        XCTAssertEqual(Array(say((1...5).map { row($0) }).lines.suffix(1)), ["And one more waits."])
        XCTAssertEqual(Array(say((1...7).map { row($0) }).lines.suffix(1)), ["And three more wait."])
    }

    func testTheTextIsSaidInAHeadsetAndOnTheLoudspeakerOnlyWithNotificationText() {
        XCTAssertTrue(Speech.withText(Speech.Out.headset, notifyText: false))
        XCTAssertFalse(Speech.withText(Speech.Out.loud, notifyText: false))
        XCTAssertTrue(Speech.withText(Speech.Out.loud, notifyText: true))
        XCTAssertEqual(say(row(1, choices: ["yes", "no"]), withText: false).lines, ["deploy asks a question. Yes, or no."])
        XCTAssertEqual(say(row(1, kind: "permission", text: "run make test"), withText: false).lines, ["deploy wants a permission."])
        XCTAssertEqual(say(row(1, kind: "done", text: "all green"), withText: false).lines, ["deploy is done."])
    }

    func testTheGateSaysNothingWithoutAVoiceInACallOrWithoutAHeadset() {
        func gate(voice: Bool = true, call: Bool = false, headset: Bool = false, loud: Bool = false, silent: Bool = false) -> Speech.Gate {
            Speech.gate(voice, call: call, headset: headset, loud: loud, silent: silent)
        }
        XCTAssertEqual(gate(voice: false, headset: true, loud: true), Speech.Gate(out: nil, why: Speech.noVoice))
        XCTAssertNil(gate(call: true, headset: true, loud: true).out)
        XCTAssertEqual(gate(), Speech.Gate(out: nil, why: "no headset"))
        XCTAssertEqual(gate(headset: true).out, Speech.Out.headset)
        XCTAssertEqual(gate(headset: true, silent: true).out, Speech.Out.headset)
        XCTAssertEqual(gate(loud: true).out, Speech.Out.loud)
        XCTAssertNil(gate(loud: true, silent: true).out)
    }

    func testEachKindHasItsLine() {
        XCTAssertEqual(Speech.line(row(1, choices: ["yes", "no"]), withText: true), "deploy asks: deploy to staging? Yes, or no.")
        var which = row(1, text: "which one", choices: ["red", "green", "blue"])
        which.text = "which one?"
        XCTAssertEqual(Speech.line(which, withText: true), "deploy asks: which one? Red, green, or blue.")
        XCTAssertEqual(Speech.line(row(1, kind: "permission", text: "run make test"), withText: true), "deploy wants a permission: run make test.")
        XCTAssertEqual(Speech.line(row(1, kind: "done", text: "all green"), withText: true), "deploy is done. all green.")
        XCTAssertEqual(Speech.line(row(1, kind: "done", text: ""), withText: true), "deploy is done.")
        XCTAssertEqual(Speech.line(row(1, kind: "idle"), withText: true), "deploy is idle.")
        XCTAssertEqual(Speech.line(row(1, kind: "other"), withText: true), "deploy waits.")
        XCTAssertEqual(Speech.line(row(1, kind: "done", name: "┌┐", text: ""), withText: true), "A pane is done.")
        XCTAssertEqual(say(row(1, kind: "idle")).lines, [])
        XCTAssertEqual(say(row(1, kind: "idle"), kinds: all).lines, ["deploy is idle."])
        XCTAssertEqual(say(row(1), kinds: []).lines, [])
    }

    func testAWaitIsSaidOncePerKindAndTime() {
        let first = say(row(1))
        XCTAssertEqual(first.lines.count, 1)
        XCTAssertEqual(say(row(1), seen: first.seen).lines, [])
        XCTAssertEqual(say(row(1, at: now + 5), seen: first.seen).lines.count, 1)
        XCTAssertEqual(say(row(1, kind: "done"), seen: first.seen).lines, ["deploy is done. deploy to staging?"])
    }

    func testAParkedPaneIsSilentAndAPaneThatWaitsAgainIsSaidAgain() {
        XCTAssertEqual(say(row(1, later: true)).lines, [])
        let first = say(row(1))
        var calm = row(1)
        calm.state = Board.quiet
        calm.kind = ""
        let quiet = Speech.next(first.seen, board: board(calm), kinds: all, withText: true)
        XCTAssertEqual(quiet.lines, [])
        XCTAssertTrue(quiet.seen.isEmpty)
        XCTAssertEqual(say(row(1), seen: quiet.seen).lines.count, 1)
    }

    func testAHubsFirstListingIsCountedNotReadOut() {
        let b = board(row(1, hub: "h1"), row(2, hub: "h1"), row(3, kind: "idle", hub: "h1"), row(4, name: "logs", hub: "h2"))
        let turn = Speech.next([:], board: b, kinds: Speech.defaultKinds, withText: true) { Keys.hub($0) == "h1" }
        XCTAssertEqual(turn.lines, ["Two panes wait.", "logs asks: deploy to staging?"])
        XCTAssertEqual(Speech.next([:], board: board(row(1)), kinds: all, withText: true) { _ in true }.lines, ["One pane waits."])
        XCTAssertEqual(Speech.next([:], board: board(), kinds: all, withText: true) { _ in true }.lines, [])
        XCTAssertEqual(Speech.next(turn.seen, board: b, kinds: Speech.defaultKinds, withText: true).lines, [])
    }

    func testTheQueueIsBoundedDropsStaleLinesAndHushes() {
        let q = Speech.Queue()
        q.add((1...9).map { "line \($0)" }, now: 0)
        XCTAssertEqual(q.size, Speech.maxQueue)
        XCTAssertEqual(q.take(1_000), "line 1")
        q.add(["late"], now: 50_000)
        XCTAssertEqual(q.take(Speech.staleMs + 1), "late")
        XCTAssertNil(q.take(Speech.staleMs + 1))
        q.add(["a", "b"], now: 0)
        q.clear()
        XCTAssertNil(q.take(0))
    }

    func testTheKindsRoundTripAndDefault() {
        XCTAssertEqual(Speech.kinds(nil), ["question", "permission", "done"])
        XCTAssertEqual(Speech.kinds(Speech.store(["idle", "done"])), ["done", "idle"])
        XCTAssertEqual(Speech.kinds(""), [])
        XCTAssertEqual(Speech.kinds("done,shout,<b>"), ["done"])
    }
}
