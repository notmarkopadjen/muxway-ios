import XCTest
@testable import MuxwayProtocol

/// The phone's gate in front of the hub, against a server that records what reaches it.
final class WatchGateTests: XCTestCase {
    private static let address = "alice-laptop/work/0.1"
    private static let paneJson = #"{"host":"alice-laptop","address":"\#(address)","session":"work","window_index":0,"pane_index":1,"pane_id":"%5","mode":"write","title":"deploy","command":"bash"}"#

    private let hub = FakeHub { r in
        if r.path.hasSuffix("/input") { return Response(204) }
        if r.path == "/v1/transcribe" && r.method == "GET" { return Response(204) }
        if r.path == "/v1/transcribe" { return json(200, #"{"text":"yes deploy it"}"#) }
        if r.header("If-None-Match") == "\"a1\"" { return Response(304) }
        return json(200, #"{"pane":\#(paneJson),"content":"$ make deploy\n\u001b[33mDeploy to prod? (y/N)\u001b[0m "}"#, headers: ["ETag": "\"a1\""])
    }
    private let token = "mxt_" + String(repeating: "B", count: 43)
    private let address = WatchGateTests.address
    private var allowed = true
    private var now: Int64 = 1_767_225_600_000
    private var panes: [Pane] = []

    override func setUp() {
        super.setUp()
        panes = [pane(address, "write"), pane("alice-laptop/work/0.2", "read")]
    }

    override func tearDown() {
        hub.close()
        super.tearDown()
    }

    private func pane(_ address: String, _ mode: String, _ choices: [String] = []) -> Pane {
        Pane(host: "alice-laptop", address: address, session: "work", windowIndex: 0, window: "main", paneIndex: 1, paneId: "%5",
             width: 80, height: 24, title: "deploy", command: "bash", mode: mode, alias: "", activity: 0,
             attention: choices.isEmpty ? nil : Attention(kind: "question", at: 1, text: "deploy?", choices: choices))
    }

    private func api() -> Api { Api(baseUrl: hub.url, token: token, userAgent: "test") }

    private func gate() -> WatchGate {
        WatchGate(apiFor: { [self] _ in api() }, panes: { [self] in panes }, allowed: { [self] in allowed }, clock: { [self] in now })
    }

    private var seen: [Request] { hub.seen }

    private func bodies() -> [String] { seen.filter { $0.path.hasSuffix("/input") }.map { $0.text } }

    func testAKeyOutsideTheWhitelistOrAnUnknownPaneNeverReachesTheHub() async {
        let g = gate()
        for bad in ["F1", "C-d", "Left", "\u{1b}[A", "", String(repeating: "x", count: 10_000)] {
            let d = await g.key("k-\(bad)", address: address, key: bad)
            XCTAssertEqual(WatchGate.refused, d.error)
        }
        let unknown = await g.key("k-unknown", address: "alice-laptop/work/9.9", key: "Enter")
        XCTAssertEqual(WatchGate.refused, unknown.error)
        let readOnly = await g.key("k-ro", address: "alice-laptop/work/0.2", key: "Enter")
        XCTAssertEqual(WatchGate.readOnly, readOnly.error)
        let read = await g.read("r-unknown", address: "alice-laptop/work/9.9", etag: "")
        XCTAssertEqual(WatchGate.refused, read.error)
        XCTAssertTrue(seen.isEmpty)
    }

    func testTextIsCleanedAndCappedAndAHeardIdMustBeKnown() async {
        let g = gate()
        for (i, bad) in ["", "\u{07}", "\u{1b}[2J", String(repeating: "a", count: 5000)].enumerated() {
            let d = await g.text("t-\(i)", address: address, text: bad, heard: "", enter: true)
            XCTAssertEqual(WatchGate.refused, d.error)
        }
        let fake = await g.text("t-fake", address: address, text: "", heard: "never-heard", enter: true)
        XCTAssertEqual(WatchGate.refused, fake.error)
        XCTAssertTrue(seen.isEmpty)
        let y = await g.text("t-y", address: address, text: "y", heard: "", enter: true)
        XCTAssertTrue(y.ok)
        now += 2_000
        let typed = await g.text("t-typed", address: address, text: "echo hi\u{07}\u{1b}[2J there", heard: "", enter: false)
        XCTAssertTrue(typed.ok)
        XCTAssertEqual([#"{"text":"y"}"#, #"{"key":"Enter"}"#, #"{"text":"echo hi there"}"#], bodies())
    }

    func testAnAnswerMustBeAChoiceTheListingCarriesForThatPane() async {
        hub.answer = { r in r.path.hasSuffix("/answer") ? Response(204) : Response(404) }
        panes = [pane(address, "write", ["yes", "no"]), pane("alice-laptop/work/0.2", "write")]
        let g = gate()
        let a1 = await g.answer("a1", address: address, choice: "maybe")
        XCTAssertEqual(WatchGate.refused, a1.error)
        let a2 = await g.answer("a2", address: "alice-laptop/work/0.2", choice: "yes")
        XCTAssertEqual(WatchGate.refused, a2.error)
        let a3 = await g.answer("a3", address: "alice-laptop/work/9.9", choice: "yes")
        XCTAssertEqual(WatchGate.refused, a3.error)
        XCTAssertTrue(seen.isEmpty)
        let a4 = await g.answer("a4", address: address, choice: "yes")
        XCTAssertTrue(a4.ok)
        XCTAssertEqual(["/v1/panes/\(address)/answer"], seen.map { $0.path })
        XCTAssertEqual([#"{"choice":"yes"}"#], seen.map { $0.text })
        allowed = false
        now += 2_000
        let a5 = await g.answer("a5", address: address, choice: "no")
        XCTAssertEqual(WatchGate.notAllowed, a5.error)
        allowed = true
        hub.answer = { _ in json(409, #"{"error":"no_question"}"#) }
        let a6 = await g.answer("a6", address: address, choice: "no")
        XCTAssertEqual(WatchGate.noQuestion, a6.error)
    }

    func testWritesAreRefusedWhileTheOwnerHasNotAllowedThem() async {
        allowed = false
        let g = gate()
        let k = await g.key("k1", address: address, key: "Enter")
        XCTAssertEqual(WatchGate.notAllowed, k.error)
        let t1 = await g.text("t1", address: address, text: "y", heard: "", enter: false)
        XCTAssertEqual(WatchGate.notAllowed, t1.error)
        let c = await g.transcribe("c1", wav: Clip.wav(Data(count: Clip.sampleRate * 2)))
        XCTAssertEqual(WatchGate.notAllowed, c.error)
        XCTAssertFalse(seen.contains { $0.method == "POST" })
        // The tail still comes: the screen shows, it cannot answer.
        let t = await g.read("r1", address: address, etag: "")
        XCTAssertEqual("", t.error)
        XCTAssertEqual(["$ make deploy", "\u{1b}[33mDeploy to prod? (y/N)\u{1b}[0m "], t.lines)
        XCTAssertTrue(t.writable)
    }

    func testTheRateLimitHoldsAtOneASecondAndTenAMinute() async {
        let g = gate()
        let k0 = await g.key("k0", address: address, key: "Enter")
        XCTAssertTrue(k0.ok)
        let k0b = await g.key("k0b", address: address, key: "Enter")
        XCTAssertEqual(WatchGate.refused, k0b.error)
        for i in 1..<WatchGate.perMinute {
            now += 1_000
            let k = await g.key("k\(i)", address: address, key: "Enter")
            XCTAssertTrue(k.ok, "write \(i)")
        }
        now += 1_000
        let over = await g.key("k-over", address: address, key: "Enter")
        XCTAssertEqual(WatchGate.refused, over.error)
        XCTAssertEqual(WatchGate.perMinute, bodies().count)
        now += 60_000
        let later = await g.key("k-later", address: address, key: "Enter")
        XCTAssertTrue(later.ok)
    }

    func testARepeatedIdWritesOnceAndAnswersTheSame() async {
        let g = gate()
        let first = await g.key("k1", address: address, key: "Enter")
        now += 5_000
        let again = await g.key("k1", address: address, key: "Enter")
        XCTAssertEqual(first, again)
        XCTAssertEqual(1, bodies().count)
    }

    func testTheTailIsPlainAndUnchangedMeansNoLines() async {
        let g = gate()
        let t = await g.read("r1", address: address, etag: "")
        XCTAssertEqual("\"a1\"", t.etag)
        XCTAssertEqual(["$ make deploy", "\u{1b}[33mDeploy to prod? (y/N)\u{1b}[0m "], t.lines)
        XCTAssertEqual("bash", t.command)
        XCTAssertTrue(t.writable)
        XCTAssertTrue(t.transcriber)
        let same = await g.read("r2", address: address, etag: "\"a1\"")
        XCTAssertNil(same.lines)
        XCTAssertEqual("\"a1\"", same.etag)
        // The transcriber was asked once.
        XCTAssertEqual(1, seen.filter { $0.path == "/v1/transcribe" }.count)
        let ro = await g.read("r3", address: "alice-laptop/work/0.2", etag: "")
        XCTAssertFalse(ro.writable)
        XCTAssertFalse(ro.transcriber)
    }

    func testAClipIsSizeCheckedBeforeTheHubAndItsTextTypedOnlyByItsId() async throws {
        let g = gate()
        let short = await g.transcribe("c-short", wav: Data(count: 100))
        XCTAssertEqual(WatchGate.tooShort, short.error)
        let big = await g.transcribe("c-big", wav: Data(count: Wire.maxClipBytes + 1))
        XCTAssertEqual(WatchGate.refused, big.error)
        XCTAssertFalse(seen.contains { $0.method == "POST" })
        let h = await g.transcribe("c1", wav: Clip.wav(Data(count: Clip.sampleRate * 2)))
        XCTAssertEqual("yes deploy it", h.text)
        let t1 = await g.text("t1", address: address, text: "", heard: "c1", enter: true)
        XCTAssertTrue(t1.ok)
        XCTAssertEqual([#"{"text":"yes deploy it"}"#, #"{"key":"Enter"}"#], bodies())
        // Heard once, typed once.
        now += 2_000
        let t2 = await g.text("t2", address: address, text: "", heard: "c1", enter: true)
        XCTAssertEqual(WatchGate.refused, t2.error)
        XCTAssertEqual(2, bodies().count)
        let clip = try XCTUnwrap(seen.first { $0.path == "/v1/transcribe" && $0.method == "POST" })
        XCTAssertEqual("audio/wav", clip.header("Content-Type"))
    }

    func testHubErrorsBecomeShortReasonsWithoutTheirText() async {
        hub.answer = { _ in json(403, #"{"error":"read_only","message":"secret-detail mxt_zzz"}"#) }
        let g = gate()
        let d = await g.key("k1", address: address, key: "Enter")
        XCTAssertEqual(WatchGate.readOnly, d.error)
        XCTAssertFalse(String(decoding: Wire.done(d), as: UTF8.self).contains("secret"))
        hub.answer = { _ in json(429, #"{"error":"rate_limited"}"#) }
        now += 2_000
        let k2 = await g.key("k2", address: address, key: "Enter")
        XCTAssertEqual(WatchGate.rateLimited, k2.error)
    }

    func testTheLaterMarkIsAWriteWithAnAnswersRules() async {
        hub.answer = { r in r.path.hasSuffix("/later") ? Response(204) : Response(404) }
        let g = gate()
        let l1 = await g.later("l1", address: "alice-laptop/work/0.2", on: true)
        XCTAssertEqual(WatchGate.readOnly, l1.error)
        let l2 = await g.later("l2", address: "alice-laptop/work/9.9", on: true)
        XCTAssertEqual(WatchGate.refused, l2.error)
        XCTAssertTrue(seen.isEmpty)
        let l3 = await g.later("l3", address: address, on: true)
        XCTAssertTrue(l3.ok)
        XCTAssertEqual(["/v1/panes/\(address)/later"], seen.map { $0.path })
        XCTAssertEqual([#"{"later":true}"#], seen.map { $0.text })
        now += 2_000
        let l4 = await g.later("l4", address: address, on: false)
        XCTAssertTrue(l4.ok)
        XCTAssertEqual(#"{"later":false}"#, seen.last?.text)
        allowed = false
        now += 2_000
        let l5 = await g.later("l5", address: address, on: true)
        XCTAssertEqual(WatchGate.notAllowed, l5.error)
    }

    func testATextFromTheWatchAsksClaudeCodeForABriefAnswerWhereTheSettingAndTheHostSaySo() async throws {
        final class Word { var setting = true; var listed = true; var asked: [String] = [] }
        let claude = "alice-laptop/work/0.3"
        let shell = address
        var code = pane(claude, "write")
        code.command = "claude"
        code.title = "✳ fixing the build"
        panes = [pane(shell, "write"), code]
        let word = Word()
        let g = WatchGate(apiFor: { [self] _ in api() }, panes: { [self] in panes }, allowed: { [self] in allowed }, clock: { [self] in now },
                          brief: { p in word.asked.append(p.address); return word.setting && word.listed })
        func inputs() throws -> [WireValue] {
            try seen.filter { $0.path.hasSuffix("/input") }.map { try XCTUnwrap(WireValue.object(of: $0.body)) }
        }
        func fields(_ v: WireValue) -> Set<String> {
            if case let .object(o) = v { return Set(o.keys) }
            return []
        }
        // The text carries the flag; the Enter after it is a key and carries nothing.
        let t1 = await g.text("t-1", address: claude, text: "why did the build fail", heard: "", enter: true)
        XCTAssertTrue(t1.ok)
        let first = try inputs()
        XCTAssertEqual(2, first.count)
        XCTAssertEqual(.string("why did the build fail"), first[0]["text"])
        XCTAssertEqual(.bool(true), first[0]["brief"])
        XCTAssertEqual(.string("Enter"), first[1]["key"])
        XCTAssertNil(first[1]["brief"])
        // Nothing is added to the text.
        XCTAssertEqual(["text", "brief"], fields(first[0]))
        // A pane that does not run Claude Code is never asked about, and gets no flag.
        hub.clear(); now += 2_000
        let t2 = await g.text("t-2", address: shell, text: "ls", heard: "", enter: false)
        XCTAssertTrue(t2.ok)
        XCTAssertEqual([["text"]], try inputs().map(fields))
        XCTAssertFalse(word.asked.contains(shell))
        // The setting off, or a host that does not list brief: the text as it always went.
        hub.clear(); now += 2_000; word.setting = false
        let t3 = await g.text("t-3", address: claude, text: "and now", heard: "", enter: false)
        XCTAssertTrue(t3.ok)
        XCTAssertEqual([["text"]], try inputs().map(fields))
        hub.clear(); now += 2_000; word.setting = true; word.listed = false
        let t4 = await g.text("t-4", address: claude, text: "and now", heard: "", enter: false)
        XCTAssertTrue(t4.ok)
        XCTAssertEqual([["text"]], try inputs().map(fields))
        // A key from the reply menu never carries it.
        hub.clear(); now += 2_000; word.listed = true
        let k1 = await g.key("k-1", address: claude, key: "Enter")
        XCTAssertTrue(k1.ok)
        XCTAssertEqual([["key"]], try inputs().map(fields))
        // A heard clip is a text like any other.
        hub.clear(); now += 2_000
        let heard = await g.transcribe("clip-1", wav: Data(count: 44 + Clip.sampleRate))
        XCTAssertEqual("yes deploy it", heard.text)
        now += 2_000
        let t5 = await g.text("t-5", address: claude, text: "", heard: "clip-1", enter: false)
        XCTAssertTrue(t5.ok)
        XCTAssertEqual([.bool(true)], try inputs().map { $0["brief"] })
        // The gate without the word (the default) never sends it.
        hub.clear(); now += 2_000
        let t6 = await gate().text("t-6", address: claude, text: "plain", heard: "", enter: false)
        XCTAssertTrue(t6.ok)
        XCTAssertEqual([["text"]], try inputs().map(fields))
    }

    // Not in the Kotlin tests, whose gate blocks its one thread: here a call suspends, and the
    // watch repeats a request it got no answer to.

    /// A request repeated while its first copy is still on its way to the hub is written once,
    /// and requests are answered in the order they came.
    @MainActor
    func testARequestRepeatedWhileTheFirstIsOnItsWayIsWrittenOnce() async {
        hub.answer = { r in
            if r.path.hasSuffix("/input") { Thread.sleep(forTimeInterval: 0.2) }
            return Response(204)
        }
        let g = gate()
        let address = self.address
        // Three tasks of the main actor, as the app's would be: each call runs there, in the order made.
        let a = Task { await g.key("k1", address: address, key: "Enter") }
        let b = Task { await g.key("k1", address: address, key: "Enter") }
        let c = Task { await g.key("k2", address: address, key: "Tab") }
        let (first, second, third) = await (a.value, b.value, c.value)
        XCTAssertTrue(first.ok)
        XCTAssertEqual(first, second)
        // The other request came inside the same second: the rate limit, not a second write.
        XCTAssertEqual(WatchGate.refused, third.error)
        XCTAssertEqual([#"{"key":"Enter"}"#], bodies())
    }
}
