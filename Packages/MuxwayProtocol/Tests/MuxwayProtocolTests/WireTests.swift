import XCTest
@testable import MuxwayProtocol

final class WireTests: XCTestCase {
    private let address = "alice-laptop/work/0.1"

    private func bytes(_ s: String) -> Data { Data(s.utf8) }
    private func jsonArray(_ lines: [String]) -> String { WireValue.render(.array(lines.map { .string($0) })) }
    private func x(_ n: Int, _ c: String = "x") -> String { String(repeating: c, count: n) }

    func testRequestsRoundTrip() {
        guard case let .read(id, addr, etag)? = Wire.request(Wire.read, bytes: Wire.read("r1", address: address, etag: "\"a1\"")) else { return XCTFail("read") }
        XCTAssertEqual("r1", id)
        XCTAssertEqual(address, addr)
        XCTAssertEqual("\"a1\"", etag)
        guard case let .key(_, _, key)? = Wire.request(Wire.key, bytes: Wire.key("k1", address: address, key: "Enter")) else { return XCTFail("key") }
        XCTAssertEqual("Enter", key)
        guard case let .text(_, _, text, textHeard, textEnter)? = Wire.request(Wire.text, bytes: Wire.text("t1", address: address, text: "y", enter: false)) else { return XCTFail("text") }
        XCTAssertEqual("y", text)
        guard case let .text(_, _, typed, _, _)? = Wire.request(Wire.text, bytes: Wire.text("t3", address: address, text: "echo hi\u{7}\u{1b}[2J\n" + x(5000, "a"), enter: true)) else { return XCTFail("typed") }
        XCTAssertEqual(Input.maxTextBytes, typed.utf16.count)
        XCTAssertTrue(typed.hasPrefix("echo hi\naaa"))
        XCTAssertEqual("", textHeard)
        XCTAssertFalse(textEnter)
        guard case let .text(_, _, heardText, heard, heardEnter)? = Wire.request(Wire.text, bytes: Wire.heardText("t2", address: address, heard: "c1", enter: true)) else { return XCTFail("heard") }
        XCTAssertEqual("", heardText)
        XCTAssertEqual("c1", heard)
        XCTAssertTrue(heardEnter)
    }

    func testAnAnswerCarriesItsChoiceCleanedAndCapped() {
        guard case let .answer(_, _, choice)? = Wire.request(Wire.answer, bytes: Wire.answer("a1", address: address, choice: "yes")) else { return XCTFail("answer") }
        XCTAssertEqual("yes", choice)
        guard case let .answer(_, _, long)? = Wire.request(Wire.answer, bytes: Wire.answer("a2", address: address, choice: x(100) + "\u{7}")) else { return XCTFail("long") }
        XCTAssertEqual(40, long.utf16.count)
    }

    func testAnswersRoundTrip() {
        let tail = Wire.Tail(id: "r1", address: address, etag: "\"b2\"", lines: ["$ make deploy", "Deploy to prod? (y/N)"], writable: true, transcriber: true)
        XCTAssertEqual(tail, Wire.tail(Wire.tail(tail)))
        let unchanged = Wire.Tail(id: "r2", address: address, etag: "\"b2\"", lines: nil, writable: false, transcriber: false)
        XCTAssertEqual(unchanged, Wire.tail(Wire.tail(unchanged)))
        let failed = Wire.Tail(id: "r3", address: address, etag: "", lines: nil, writable: false, transcriber: false, error: "refused")
        XCTAssertEqual(failed, Wire.tail(Wire.tail(failed)))
        XCTAssertEqual(Wire.Done(id: "k1", ok: true), Wire.done(Wire.done(Wire.Done(id: "k1", ok: true))))
        XCTAssertEqual(Wire.Done(id: "k2", ok: false, error: "read_only"), Wire.done(Wire.done(Wire.Done(id: "k2", ok: false, error: "read_only"))))
        XCTAssertEqual(Wire.Heard(id: "c1", text: "yes deploy it"), Wire.heard(Wire.heard(Wire.Heard(id: "c1", text: "yes deploy it"))))
        XCTAssertEqual(Wire.Heard(id: "c2", text: "", error: "too_short"), Wire.heard(Wire.heard(Wire.Heard(id: "c2", text: "", error: "too_short"))))
    }

    func testAHostileRequestIsDropped() {
        XCTAssertNil(Wire.request(Wire.read, bytes: Data()))
        XCTAssertNil(Wire.request(Wire.read, bytes: bytes("nope")))
        XCTAssertNil(Wire.request(Wire.read, bytes: bytes("[1,2]")))
        XCTAssertNil(Wire.request("/pane/other", bytes: Wire.read("r1", address: address, etag: "")))
        XCTAssertNil(Wire.request(Wire.read, bytes: Wire.read("", address: address, etag: "")))
        XCTAssertNil(Wire.request(Wire.read, bytes: Wire.read("r1", address: "../../etc/passwd", etag: "")))
        XCTAssertNil(Wire.request(Wire.read, bytes: Wire.read("r1", address: "alice-laptop/work/0.1\u{1b}[2J", etag: "")))
        XCTAssertNil(Wire.request(Wire.read, bytes: Wire.read("r1", address: x(300, "a"), etag: "")))
        let big = bytes("{\"id\":\"r1\",\"address\":\"\(address)\",\"pad\":\"\(x(Wire.maxBytes))\"}")
        XCTAssertNil(Wire.request(Wire.read, bytes: big))
        // Wrong types become defaults, never a throw.
        guard case let .key(oddId, _, oddKey)? = Wire.request(Wire.key, bytes: bytes("{\"id\":7,\"address\":\"\(address)\",\"key\":[\"Enter\"]}")) else { return XCTFail("odd") }
        XCTAssertEqual("7", oddId)
        XCTAssertFalse(Wire.keys.contains(oddKey))
        guard case let .key(_, _, raw)? = Wire.request(Wire.key, bytes: Wire.key("k", address: address, key: "\u{1b}[A")) else { return XCTFail("raw") }
        XCTAssertEqual("", raw)
    }

    func testAHostileTailIsCappedAndCleaned() {
        XCTAssertNil(Wire.tail(Data()))
        XCTAssertNil(Wire.tail(bytes("{\"id\":\"r1\"}")))
        XCTAssertNil(Wire.tail(Data(repeating: UInt8(ascii: "x"), count: 2 << 20)))
        let flood = (1...10_000).map { "line \($0)" }
        XCTAssertNil(Wire.tail(bytes("{\"id\":\"r1\",\"address\":\"\(address)\",\"lines\":\(jsonArray(flood))}")))
        let lines = (1...1_000).map { "line \($0) \u{7}\u{1b}[31m" }
        let doc = bytes("{\"id\":\"r1\",\"address\":\"\(address)\",\"lines\":\(jsonArray(lines)),\"writable\":\"yes\"}")
        guard let t = Wire.tail(doc) else { return XCTFail("tail") }
        XCTAssertEqual(Wire.maxLines, t.lines?.count)
        XCTAssertEqual("line 1000 \u{1b}[31m", t.lines?.last)
        XCTAssertFalse(t.writable)
        let long = Wire.tail(Wire.tail(Wire.Tail(id: "r1", address: address, etag: "", lines: [x(5000, "y")], writable: true, transcriber: true)))
        XCTAssertEqual(Wire.maxLine, long?.lines?[0].utf16.count)
        let wrong = Wire.tail(bytes("{\"id\":\"r1\",\"address\":\"\(address)\",\"lines\":\"not a list\"}"))
        XCTAssertNotNil(wrong)
        XCTAssertNil(wrong?.lines)
    }

    func testAHostileHeardIsCleaned() {
        guard let h = Wire.heard(bytes("{\"id\":\"c1\",\"text\":\"rm -rf\\u0000 /\\u001b[2J\\n\(x(5000, "a"))\"}")) else { return XCTFail("heard") }
        XCTAssertTrue(h.text.hasPrefix("rm -rf /\n"))
        XCTAssertEqual(Input.maxTextBytes, h.text.utf16.count)
        XCTAssertNil(Wire.heard(bytes("{\"text\":\"no id\"}")))
    }

    func testTheTailIsTheLastLinesWithColourAndNothingElse() {
        let content = (1...50).map { "\u{1b}[32mline \($0)\u{1b}[0m\u{1b}]0;title\u{7}\u{1b}[2J" }.joined(separator: "\n") + "\n\n"
        let lines = Wire.lines(content)
        XCTAssertEqual(Wire.tailLines, lines.count)
        XCTAssertEqual("\u{1b}[32mline 11\u{1b}[0m", lines.first)
        XCTAssertEqual("\u{1b}[32mline 50\u{1b}[0m", lines.last)
        guard let back = Wire.tail(Wire.tail(Wire.Tail(id: "r", address: address, etag: "", lines: lines, writable: true, transcriber: true, error: "", command: "claude"))) else { return XCTFail("back") }
        XCTAssertEqual(lines, back.lines)
        XCTAssertEqual("claude", back.command)
        XCTAssertEqual("line 11", Ansi.plain(back.lines?[0] ?? ""))
        XCTAssertEqual(["one"], Wire.lines("one"))
        XCTAssertEqual([""], Wire.lines(""))
    }

    func testNoMessageCarriesATokenOrAHub() {
        let all: [Data] = [
            Wire.read("r", address: address, etag: ""), Wire.key("k", address: address, key: "Enter"), Wire.text("t", address: address, text: "y", enter: true),
            Wire.tail(Wire.Tail(id: "r", address: address, etag: "\"e\"", lines: ["x"], writable: true, transcriber: true)), Wire.done(Wire.Done(id: "k", ok: true)), Wire.heard(Wire.Heard(id: "c", text: "hi")),
        ]
        for m in all {
            let s = String(decoding: m, as: UTF8.self)
            XCTAssertFalse(s.contains("mxt_"))
            XCTAssertFalse(s.contains("http"))
            XCTAssertFalse(s.contains("token"))
        }
    }

    func testALaterRequestCarriesItsMark() {
        guard case let .later(id, addr, on)? = Wire.request(Wire.later, bytes: Wire.later("l1", address: address, on: true)) else { return XCTFail("later") }
        XCTAssertEqual("l1", id)
        XCTAssertEqual(address, addr)
        XCTAssertTrue(on)
        guard case let .later(_, _, off)? = Wire.request(Wire.later, bytes: Wire.later("l2", address: address, on: false)) else { return XCTFail("off") }
        XCTAssertFalse(off)
        XCTAssertNil(Wire.request(Wire.later, bytes: Wire.later("l3", address: "not an address", on: true)))
    }
}
