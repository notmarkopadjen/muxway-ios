import Foundation
import XCTest
@testable import MuxwayProtocol

private extension Array {
    /// The one element there is; a failure when there are none or several.
    func single() throws -> Element {
        if count != 1 { throw E2EFailure("expected one element, there are \(count)") }
        return self[0]
    }

    /// The one element `ok` holds for.
    func single(_ ok: (Element) -> Bool) throws -> Element { try filter(ok).single() }

    /// The first element `ok` holds for; a failure when there is none.
    func must(_ ok: (Element) -> Bool) throws -> Element {
        guard let e = first(where: ok) else { throw E2EFailure("no element matches") }
        return e
    }
}

private extension String {
    /// The rows of a text, a line break of any kind between them.
    var rows: [String] {
        split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }).map(String.init)
    }

    var trimmed: String { JavaText.trim(self) }
    var trimmedEnd: String { JavaText.trimEnd(self) }

    /// What comes before the first `sep`, or all of it.
    func before(_ sep: Character) -> String { firstIndex(of: sep).map { String(self[..<$0]) } ?? self }
}

/// What the gate's closures read: the listing the test fetched last, and the owner's switch.
private final class Listed: @unchecked Sendable {
    var panes: [Pane] = []
    var allowed = true
}

/// The protocol layer against a real hub, agent and tmux, through a recording
/// relay. Security tests first (s), then features (f), then the log check (z).
/// Skipped unless scripts/e2e.sh provides MUXWAY_BIN.
final class E2ETests: XCTestCase {
    private static let agent = "muxway-ios-e2e"
    private var core: Core!
    private var relay: Relay!
    private var cleanups: [() -> Void] = []

    override func setUp() async throws {
        try XCTSkipIf(Env.bin == nil, "MUXWAY_BIN not set: end-to-end tests need the core binary")
    }

    override func tearDown() async throws {
        for c in cleanups.reversed() { c() }
        cleanups = []
        relay = nil
        core = nil
    }

    /// The test's own name, as its log directory is called: `testS01_…`.
    private var method: String {
        let n = name.replacingOccurrences(of: "]", with: "")
        return n.split(whereSeparator: { $0 == "." || $0 == " " }).last.map(String.init) ?? n
    }

    private func setup(expose: String? = "--write", write: String? = "\(testHost)/*", revoke: Bool = false, allowSessions: Bool = false,
                       sttUrl: String? = nil, allowClose: Bool = false, inbox: Bool = false, preview: URL? = nil) throws -> (Api, String) {
        let logs = Env.logs(method)
        let core = Core(logs)
        self.core = core
        // Before the start, so a hub that came up and an agent that did not are both ended.
        cleanups.append { core.close() }
        try core.start(expose: expose, allowSessions: allowSessions, sttUrl: sttUrl, allowClose: allowClose, inbox: inbox, preview: preview)
        let tok = try core.token(write: write)
        if revoke { try core.revokeAll() }
        let relay = Relay(core.url, logs)
        self.relay = relay
        cleanups.append { relay.close() }
        return (client(tok), tok)
    }

    /// A client of the hub through the relay, with that token.
    private func client(_ tok: String) -> Api { Api(baseUrl: relay.url, token: tok, userAgent: E2ETests.agent) }

    private func waitPane(_ contains: String) async throws {
        try await waitFor("pane shows \(contains)") { self.core.pane().contains(contains) }
    }

    private func pause(_ ms: UInt64) async throws { try await Task.sleep(nanoseconds: ms * 1_000_000) }

    private func now() -> Int64 { Int64(Date().timeIntervalSince1970) }

    /// A read that must answer with a screen.
    private func read(_ api: Api, _ address: String, _ lines: Int, file: StaticString = #filePath, line: UInt = #line) async throws -> PaneRead {
        let r = try await api.read(address, lines: lines, etag: nil)
        return try XCTUnwrap(r, file: file, line: line)
    }

    /// The code of the hub's refusal of `body`.
    private func code<T>(_ body: @autoclosure () async throws -> T, file: StaticString = #filePath, line: UInt = #line) async -> String? {
        await refusal(try await body(), file: file, line: line)?.code
    }

    private let quiet: (Pane) -> Lens.Status = { Lens.status($0, lastKind: nil, changed: false) }

    /// A 2×2 PNG, made for the test.
    private let png = E2ETests.hexBytes("89504e470d0a1a0a0000000d49484452000000020000000208060000007" +
        "2b60d24000000164944415478" + "9c63f8cfc0f09f81e13f03c37f06001af605fd958bd81d0000000049454e44ae426082")

    private static func hexBytes(_ hex: String) -> Data {
        let digits = Array(hex.utf8)
        var out = Data(capacity: digits.count / 2)
        var i = 0
        while i + 1 < digits.count {
            out.append(UInt8(String(decoding: digits[i...i + 1], as: UTF8.self), radix: 16) ?? 0)
            i += 2
        }
        return out
    }

    private func inboxFiles() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: core.inbox, includingPropertiesForKeys: nil)) ?? []
    }

    /// False when this hub has mouse input, else true, a reason to skip: an older hub answers bad_json.
    private func mouseUnsupported(_ api: Api, _ address: String) async throws -> Bool {
        do {
            try await api.mouse(address, button: "left", x: 1, y: 1)
            return false
        } catch let e as ApiError {
            return e.code == "bad_json"
        }
    }

    /// A raw body with the bearer token, as a hostile or odd client would send it; the status.
    private func post(_ tok: String, _ address: String, _ body: String, op: String = "input") async throws -> Int {
        try await raw(tok, "POST", "/v1/panes/\(address)/\(op)", body)
    }

    /// A raw request to any path with the bearer token, as a hostile or odd client would send it; the status.
    private func raw(_ tok: String, _ method: String, _ path: String, _ body: String) async throws -> Int {
        try await Http.call(method, "\(core.url)\(path)", headers: ["Authorization": "Bearer \(tok)", "Content-Type": "application/json"],
                            body: Data(body.utf8)).status
    }

    /// A request without a token, as an observer's browser sends it: the status, and the share cookie it set.
    private func observer(_ method: String, _ path: String, body: String? = nil, cookie: String? = nil) async throws -> (status: Int, cookie: String?) {
        var headers = ["X-Muxway-Client": "e2e"]
        if let cookie { headers["Cookie"] = "muxway_share=\(cookie)" }
        if body != nil { headers["Content-Type"] = "application/json" }
        let a = try await Http.call(method, "\(core.url)\(path)", headers: headers, body: body.map { Data($0.utf8) })
        var set: String?
        if let h = a.header("Set-Cookie"), let r = h.range(of: "muxway_share=") {
            let value = String(h[r.upperBound...]).before(";")
            if !value.isEmpty { set = value }
        }
        return (a.status, set)
    }

    /// Runs `cat -v` with mouse reporting on, so every mouse byte shows as text.
    private func catWithMouse(_ api: Api, _ address: String) async throws {
        try await api.type(address, text: "printf '\\033[?1000h\\033[?1006h'; cat -v")
        try await api.key(address, name: "Enter")
        try await waitFor("cat running") { self.core.command() == "cat" }
    }

    // --- security ---

    func testS01_revokedTokenIsRefusedWithoutEchoingIt() async throws {
        let (api, tok) = try setup(revoke: true)
        guard let e = await refusal(try await api.panes()) else { return }
        XCTAssertEqual(401, e.status)
        XCTAssertEqual("unauthorized", e.code)
        XCTAssertFalse("\(e)".contains(String(tok.dropFirst(4).prefix(16))), "token in the error")
    }

    func testS02_tokenTravelsInTheBearerHeaderNeverInAUrl() async throws {
        let (api, tok) = try setup()
        _ = try await api.hosts()
        _ = try await api.panes()
        _ = try await api.read("\(testHost)/work/0.0", lines: 50, etag: nil)
        try await api.key("\(testHost)/work/0.0", name: "Enter")
        _ = try await api.events(nil, wait: 0)
        XCTAssertEqual(5, relay.seen.count)
        // Messages never quote the token: a failure would land in results.xml.
        for r in relay.seen {
            XCTAssertFalse(r.path.contains(tok), "token in \(r.path.prefix(40))")
            XCTAssertTrue(r.headers["authorization"] == "Bearer \(tok)", "Authorization is not Bearer <token>")
            XCTAssertNil(r.headers["x-muxway-token"])
        }
    }

    func testS03_readOnlyTokenSeesTheModeAndCannotType() async throws {
        let (api, _) = try setup(write: nil)
        let pane = try await api.panes().single()
        XCTAssertEqual("read", pane.mode)
        XCTAssertFalse(pane.writable)
        let before = core.pane()
        guard let e = await refusal(try await api.type("\(testHost)/work/0.0", text: "echo nope")) else { return }
        XCTAssertEqual(403, e.status)
        XCTAssertEqual("read_only", e.code)
        XCTAssertEqual("Read only", e.message)
        try await pause(300)
        XCTAssertEqual(before, core.pane())
    }

    func testS04_readOnlyMarkRefusesWriteEvenWithAWriteGrant() async throws {
        let (api, _) = try setup(expose: nil)
        let pane = try await api.panes().single()
        XCTAssertFalse(pane.writable)
        let refused = await code(try await api.key("\(testHost)/work/0.0", name: "Enter"))
        XCTAssertEqual("read_only", refused)
    }

    func testS04b_readOnlyPaneRefusesAResize() async throws {
        let (api, _) = try setup(expose: nil)
        let before = try await api.panes().single().width
        let refused = await code(try await api.resize("\(testHost)/work/0.0", cols: 40, rows: 12))
        XCTAssertEqual("read_only", refused)
        let after = try await api.panes().single().width
        XCTAssertEqual(before, after)
    }

    func testS04c_mouseIsRefusedWhereTheProgramHasNoMouseAndOnReadOnlyPanes() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        if try await mouseUnsupported(api, address) { throw XCTSkip("hub without mouse input") }
        let before = core.pane()
        let noMouse = await code(try await api.mouse(address, button: "left", x: 2, y: 2))
        XCTAssertEqual("bad_input", noMouse)
        try await pause(300)
        XCTAssertEqual(before, core.pane())
        XCTAssertFalse(core.pane().contains("[<"))
        let ro = client(try core.token(write: nil))
        let readOnly = await code(try await ro.mouse(address, button: "left", x: 2, y: 2))
        XCTAssertEqual("read_only", readOnly)
    }

    func testS04d_aWheelCountIsCappedAndGoesWithTheWheelOnly() async throws {
        let (api, tok) = try setup()
        let address = "\(testHost)/work/0.0"
        if try await mouseUnsupported(api, address) { throw XCTSkip("hub without mouse input") }
        try await catWithMouse(api, address)
        if try await post(tok, address, #"{"mouse":{"button":"wheeldown","x":1,"y":1,"count":2}}"#) != 204 {
            throw XCTSkip("hub without wheel count")
        }
        try await waitPane("^[[<65;1;1M^[[<65;1;1M")
        for bad in [
            #"{"mouse":{"button":"left","x":1,"y":1,"count":2}}"#,
            #"{"mouse":{"button":"wheeldown","x":1,"y":1,"count":51}}"#,
            #"{"mouse":{"button":"wheelup","x":1,"y":1,"count":-1}}"#,
            #"{"mouse":{"button":"wheelup","x":1,"y":1,"count":"9"}}"#,
        ] {
            let status = try await post(tok, address, bad)
            XCTAssertEqual(400, status, bad)
        }
        XCTAssertEqual(2, Rx("\\^\\[\\[<").findAll(core.pane()).count)
        await assertInvalid(try await api.mouse(address, button: "wheelup", x: 1, y: 1, count: 51))
        await assertInvalid(try await api.mouse(address, button: "left", x: 1, y: 1, count: 2))
        try await api.key(address, name: "C-c")
        try await waitFor("shell back") { self.core.command() == "bash" }
    }

    func testS04e_aWindowLayoutNamesExactlyTheWindowsPanesAndMovingThemNeedsWriteOnAll() async throws {
        let (api, tok) = try setup()
        let address = "\(testHost)/work/0.0"
        try await api.split(testHost, session: "work", window: 0, direction: "h")
        try await waitFor("two panes") { try await api.panes().count == 2 }
        let ids = try await api.panes().map { $0.paneId }
        let stacked = WindowLayout.Node.split(horizontal: false, children: [.leaf(index: 0), .leaf(index: 1)])
        let sizes = [WindowLayout.Size(cols: 60, rows: 20), WindowLayout.Size(cols: 60, rows: 15)]
        let before = core.layout()
        // On a host that lists move a fit never moves panes: a layout that means to says so.
        // A host that does not moves them by the layout's shape, and its hub may not know the field.
        let moves = try await api.hosts().single { $0.name == testHost }.move
        let say = moves ? #","move":true"# : ""
        // A stranger's id (the agent's bad_input), a pane left out (a move the hub reads as not
        // allowed), the pane scope, a layout past the cap: all refused, nothing moved.
        let stranger = try WindowLayout.exact(stacked, sizes: sizes, ids: [ids[0], "%999"]).layout
        var status = try await post(tok, address, #"{"cols":60,"rows":36,"scope":"window","layout":"\#(stranger)"}"#, op: "resize")
        XCTAssertEqual(400, status)
        let one = try WindowLayout.exact(.leaf(index: 0), sizes: Array(sizes.prefix(1)), ids: Array(ids.prefix(1))).layout
        status = try await post(tok, address, #"{"cols":60,"rows":20,"scope":"window","layout":"\#(one)"\#(say)}"#, op: "resize")
        XCTAssertEqual(403, status)
        let both = try WindowLayout.exact(stacked, sizes: sizes, ids: ids)
        if moves {
            // Without the word the same layout is a fit, which the agent reads against the live
            // window: it does not name the window's panes. Move goes with a layout and the window scope.
            status = try await post(tok, address, #"{"cols":60,"rows":20,"scope":"window","layout":"\#(one)"}"#, op: "resize")
            XCTAssertEqual(400, status)
            status = try await post(tok, address, #"{"cols":60,"rows":36,"scope":"window","move":true}"#, op: "resize")
            XCTAssertEqual(400, status)
            status = try await post(tok, address, #"{"cols":60,"rows":36,"layout":"\#(both.layout)","move":true}"#, op: "resize")
            XCTAssertEqual(400, status)
        }
        status = try await post(tok, address, #"{"cols":60,"rows":36,"layout":"\#(both.layout)"}"#, op: "resize")
        XCTAssertEqual(400, status)
        let long = "0000," + String(repeating: "1x1,0,0,1,", count: 300)
        status = try await post(tok, address, #"{"cols":60,"rows":36,"scope":"window","layout":"\#(long)"}"#, op: "resize")
        XCTAssertEqual(400, status)
        XCTAssertEqual(before, core.layout())
        // A token that may write only one pane of the window sizes it but does not move its panes.
        let partial = client(try core.token(write: address))
        guard let e = await refusal(try await partial.resize(address, cols: both.cols, rows: both.rows, window: true, layout: both.layout, move: moves)) else { return }
        XCTAssertEqual("read_only", e.code)
        XCTAssertEqual(before, core.layout())
        if moves {
            // The same layout as a fit, with no move: the size is taken, the layout dropped, and
            // the panes stay side by side where they were, for that token and for one that may move them.
            let places = try await api.panes().map { "\($0.address) \($0.paneId)" }
            let dropped = try await partial.resize(address, cols: both.cols, rows: both.rows, window: true, layout: both.layout)
            XCTAssertTrue(dropped.layoutDropped)
            XCTAssertTrue(dropped.panes.isEmpty)
            XCTAssertTrue(core.layout().contains("{") && !core.layout().contains("["), core.layout())
            try await pause(1_100)
            let again = try await api.resize(address, cols: both.cols, rows: both.rows, window: true, layout: both.layout)
            XCTAssertTrue(again.layoutDropped)
            XCTAssertTrue(core.layout().contains("{") && !core.layout().contains("["), core.layout())
            let after = try await api.panes().map { "\($0.address) \($0.paneId)" }
            XCTAssertEqual(places, after)
        }
    }

    func testS05_hostileAnswersAreCappedCleanedOrRefused() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        for mode in ["big", "garbage", "html"] {
            relay.mode = mode
            let refused = await code(try await api.read(address, lines: 50, etag: nil))
            XCTAssertEqual("bad_answer", refused, mode)
        }
        relay.mode = "control"
        let r = try await read(api, address, 50)
        XCTAssertEqual("ok \u{1b}[31mred nul\nend\n", r.content)
        relay.mode = "normal"
        let real = try await read(api, address, 50)
        XCTAssertTrue(real.content.contains("$"))
    }

    func testS06_controlCharactersNeverReachThePane() async throws {
        let (api, _) = try setup()
        try await api.type("\(testHost)/work/0.0", text: "echo \u{1b}[31m\u{07}a\u{00}b\r\n")
        try await api.key("\(testHost)/work/0.0", name: "Enter")
        try await waitPane("echo ab")
        XCTAssertFalse(core.pane().contains("\u{1b}"))
        let e = await thrown(try await api.key("\(testHost)/work/0.0", name: "C-;"))
        XCTAssertEqual("unknown key", (e as? Api.Invalid)?.what)
    }

    // --- features ---

    func testF07_listHostsAndPanes() async throws {
        let (api, _) = try setup()
        let host = try await api.hosts().single()
        XCTAssertEqual(testHost, host.name)
        XCTAssertTrue(host.online)
        let pane = try await api.panes().single()
        XCTAssertEqual("\(testHost)/work/0.0", pane.address)
        XCTAssertEqual("work/0.0", pane.label)
        XCTAssertEqual("write", pane.mode)
        XCTAssertEqual("bash", pane.command)
        XCTAssertEqual("test-pane", pane.title)
        XCTAssertNil(pane.attention)
    }

    func testF08_readAPaneThenTypeAndSendEnter() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        try await waitFor("the prompt") { self.core.pane().contains("$") }
        let r = try await read(api, address, 20)
        // Rows come as the terminal shows them: the prompt's trailing blank is not among them.
        XCTAssertTrue(r.content.rows.contains { $0.trimmedEnd == "$" }, r.content)
        XCTAssertTrue(r.etag.hasPrefix("\""))
        try await api.type(address, text: "echo hi there")
        try await api.key(address, name: "Enter")
        try await waitPane("hi there")
        try await waitFor("read shows the output") { try await self.read(api, address, 20).content.contains("hi there") }
    }

    func testF08c_aKeysEchoRidesOnTheInputsAnswer() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        try await waitFor("the prompt") { self.core.pane().contains("$") }
        relay.clear()
        // The text's echo comes back on the input's own answer: one request, no read between.
        let answered = try await api.type(address, text: "echo ride", lines: 20)
        let typed = try XCTUnwrap(answered, "the input answered with the screen")
        XCTAssertTrue(typed.content.contains("echo ride"), typed.content)
        XCTAssertTrue(typed.etag.hasPrefix("\""))
        let reqs = relay.seen
        XCTAssertEqual(1, reqs.count, reqs.map { "\($0.method) \($0.path)" }.joined(separator: ", "))
        XCTAssertEqual("POST", reqs.first?.method)
        XCTAssertEqual("/v1/panes/\(address)/input?read=1&lines=20&ansi=1", reqs.first?.path)
        // Enter the same way; what the command prints later is for the next read.
        let entered = try await api.key(address, name: "Enter", lines: 20)
        XCTAssertNotNil(entered)
        try await waitPane("ride")
        try await waitFor("read shows the output") { try await self.read(api, address, 20).content.rows.contains { $0.trimmed == "ride" } }
    }

    func testF08b_twoLinesArePastedAsOneBlockThatEnterRuns() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        try await api.type(address, text: "echo first-$((1+1))\necho second-$((2+2))")
        try await waitPane("echo second-")
        try await api.key(address, name: "Enter")
        try await waitPane("first-2")
        try await waitPane("second-4")
        XCTAssertEqual("", core.tmux("list-buffers").trimmed)
    }

    func testF09_controlCStopsARunningCommand() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        try await api.type(address, text: "sleep 100")
        try await api.key(address, name: "Enter")
        try await waitFor("sleep running") { self.core.command() == "sleep" }
        try await api.key(address, name: "C-c")
        try await waitFor("shell back") { self.core.command() == "bash" }
    }

    func testF10_unchangedPaneAnswersNotModified() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        let r = try await read(api, address, 20)
        let same = try await api.read(address, lines: 20, etag: r.etag)
        XCTAssertNil(same)
        try await api.type(address, text: "echo changed")
        try await api.key(address, name: "Enter")
        try await waitPane("echo changed")
        let changed = try await api.read(address, lines: 20, etag: r.etag)
        XCTAssertNotNil(changed)
    }

    func testF11_aNotificationArrivesOnTheLongPollAndMarksThePane() async throws {
        let (api, _) = try setup()
        let cursor = try await api.events(nil, wait: 0).next
        let core = self.core!
        let t = Task.detached {
            try await Task.sleep(nanoseconds: 500_000_000)
            try core.notify("question", text: "deploy to staging?")
        }
        let ev = try await api.events(cursor, wait: 10)
        _ = try await t.value
        let e = try ev.events.single()
        XCTAssertEqual("question", e.kind)
        XCTAssertEqual("deploy to staging?", e.text)
        XCTAssertEqual("\(testHost)/work/0.0", e.address)
        XCTAssertTrue(ev.next >= e.seq)
        let pane = try await api.panes().single()
        XCTAssertEqual("question", pane.attention?.kind)
        try await api.key("\(testHost)/work/0.0", name: "Enter")
        try await waitFor("attention cleared") { try await api.panes().single().attention == nil }
    }

    func testF12_hostOfflineIsSaidSo() async throws {
        let (api, _) = try setup()
        core.stop("agent")
        try await waitFor("host offline") { try await !api.hosts().single().online }
        var listed = try await api.panes().count
        XCTAssertEqual(0, listed)
        guard let e = await refusal(try await api.read("\(testHost)/work/0.0", lines: 20, etag: nil)) else { return }
        XCTAssertEqual("host_offline", e.code)
        XCTAssertEqual("Host offline", e.message)
        try core.startAgent()
        try await waitFor("host back") { try await api.hosts().single().online }
        listed = try await api.panes().count
        XCTAssertEqual(1, listed)
    }

    func testF13_colourReachesTheClientAsAStyledSpan() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        try await api.type(address, text: "printf '\\033[32mgreen-word\\033[0m\\n'")
        try await api.key(address, name: "Enter")
        try await waitPane("green-word")
        try await waitFor("read shows the word") { try await self.read(api, address, 20).content.contains("green-word") }
        let content = try await read(api, address, 20).content
        let spans = Ansi.rows(content, cols: 0).flatMap { $0 }
        let green = spans.filter { $0.text.contains("green-word") }
        XCTAssertTrue(green.count >= 1, "one span with the word")
        XCTAssertEqual(2, green.last?.style.fg)
        XCTAssertTrue(spans.contains { $0.style == Ansi.Style.plain && $0.text.contains("$") }, "the prompt is plain")
    }

    func testF14_shiftTabIsANamedKey() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        try await api.type(address, text: "cat -v")
        try await api.key(address, name: "Enter")
        try await waitFor("cat running") { self.core.command() == "cat" }
        try await api.key(address, name: "BTab")
        try await waitPane("^[[Z")
        try await api.key(address, name: "C-c")
        try await waitFor("shell back") { self.core.command() == "bash" }
    }

    func testF15_fitSizesThePaneOnTheHostAndReleasesIt() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        let before = try await api.panes().single()
        let fitted = try await api.resize(address, cols: 40, rows: 12).pane
        XCTAssertEqual(40, fitted.width)
        XCTAssertEqual(12, fitted.height)
        try await waitFor("tmux shows 40 columns") { self.core.width() == 40 }
        try await api.type(address, text: "echo " + String(repeating: "x", count: 50))
        try await api.key(address, name: "Enter")
        try await waitPane("xxxxx")
        let width = try await api.panes().single().width
        XCTAssertEqual(40, width)
        // A line the terminal wrapped at 40 columns stays on its rows in JSON.
        let rows = try await read(api, address, 20).content.rows.map { $0.trimmedEnd }
        XCTAssertTrue(rows.contains(String(repeating: "x", count: 40)) && rows.contains(String(repeating: "x", count: 10)), "\(rows)")
        XCTAssertFalse(rows.contains { $0.utf16.count > 40 })
        try await api.release(address)
        try await waitFor("tmux is back to its own size") { self.core.width() == before.width }
    }

    func testF16_aClickReachesAProgramThatAskedForTheMouse() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        if try await mouseUnsupported(api, address) { throw XCTSkip("hub without mouse input") }
        try await catWithMouse(api, address)
        try await api.mouse(address, button: "left", x: 5, y: 3)
        try await waitPane("^[[<0;5;3M")
        try await waitPane("^[[<0;5;3m")
        try await api.key(address, name: "C-c")
        try await waitFor("shell back") { self.core.command() == "bash" }
    }

    func testF16b_aCountedWheelTurnsThatManyNotches() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        if try await mouseUnsupported(api, address) { throw XCTSkip("hub without mouse input") }
        try await catWithMouse(api, address)
        do {
            try await api.mouse(address, button: "wheeldown", x: 5, y: 3, count: 3)
        } catch let e as ApiError {
            if e.code == "bad_input" { throw XCTSkip("hub without wheel count") }
            throw e
        }
        try await waitPane("^[[<65;5;3M^[[<65;5;3M^[[<65;5;3M")
        // The queue's shape, delivered: an older hub is not in the test environment, so the counted path.
        let q = WheelQueue()
        q.add(true, x: 6, y: 2, count: 2)
        let next = try XCTUnwrap(q.next())
        let counted = try await Wheel.deliver(api, address: address, n: next, counted: true)
        XCTAssertTrue(counted)
        try await waitPane("^[[<64;6;2M^[[<64;6;2M")
        try await api.key(address, name: "C-c")
        try await waitFor("shell back") { self.core.command() == "bash" }
    }

    func testF17_theBoardRanksANotifiedPaneFirstUntilItIsAnswered() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        core.tmux("split-window", "-t", "work:0", "-h")
        try core.cli("expose", "--tmux-name", core.tmux, "-t", "work:0.1", "--write")
        try await waitFor("two panes listed") { try await api.panes().count == 2 }
        var panes = try await api.panes()
        let calm = Board.rank(panes, at: 1, withText: false, status: quiet)
        XCTAssertEqual([Board.quiet, Board.quiet], calm.rows.map { $0.state })
        XCTAssertEqual(address, calm.rows.first?.address)
        try core.notify("question", text: "deploy to staging?")
        try await waitFor("attention listed") { try await api.panes().contains { $0.attention != nil } }
        panes = try await api.panes()
        let asked = Board.rank(panes, at: 2, withText: true, status: quiet)
        let top = try XCTUnwrap(asked.rows.first)
        XCTAssertEqual(address, top.address)
        XCTAssertEqual(Board.waiting, top.state)
        XCTAssertEqual("question", top.kind)
        XCTAssertEqual("deploy to staging?", top.text)
        XCTAssertEqual(1, asked.waiting)
        XCTAssertEqual(asked, Board.parse(asked.json()))
        try await api.key(address, name: "Enter")
        try await waitFor("attention cleared") { try await api.panes().allSatisfy { $0.attention == nil } }
        panes = try await api.panes()
        XCTAssertEqual(0, Board.rank(panes, at: 3, withText: false, status: quiet).waiting)
    }

    func testF18_aSplitMakesAWritableSiblingAndSessionsNeedTheAgentsFlag() async throws {
        let (api, _) = try setup()
        let sessions = try await api.hosts().single().sessions
        XCTAssertFalse(sessions)
        guard let e = await refusal(try await api.newSession(testHost, name: "scratch")) else { return }
        XCTAssertEqual(404, e.status)
        XCTAssertEqual("not_found", e.code)
        // The mark sits on the pane alone; the split carries it over.
        let made = try await api.split(testHost, session: "work", window: 0, direction: "v")
        XCTAssertEqual("\(testHost)/work/0.1", made.address)
        XCTAssertTrue(made.writable)
        let listed = try await api.panes().count
        XCTAssertEqual(2, listed)
        try await waitFor("the new shell") { self.core.tmux("capture-pane", "-p", "-t", made.paneId).contains("$") }
        await assertInvalid(try await api.split(testHost, session: "work", window: 0, direction: "x"))
        await assertInvalid(try await api.newSession(testHost, name: "Scratch!"))
        XCTAssertEqual("work", core.tmux("list-sessions", "-F", "#{session_name}"))
    }

    func testF19_aSessionStartsWhereTheAgentAllowsItAndNotForAReadOnlyToken() async throws {
        let (api, _) = try setup(allowSessions: true)
        let sessions = try await api.hosts().single().sessions
        XCTAssertTrue(sessions)
        let readOnly = client(try core.token(write: nil))
        guard let e = await refusal(try await readOnly.newSession(testHost, name: "scratch")) else { return }
        XCTAssertEqual(403, e.status)
        XCTAssertEqual("read_only", e.code)
        let made = try await api.newSession(testHost, name: "scratch")
        XCTAssertEqual("\(testHost)/scratch/0.0", made.address)
        XCTAssertTrue(made.writable)
        try await waitFor("the session's shell") { self.core.tmux("capture-pane", "-p", "-t", made.paneId).contains("$") }
        // The name is taken now; another token, since one creation per two seconds is each one's.
        let another = client(try core.token())
        guard let again = await refusal(try await another.newSession(testHost, name: "scratch")) else { return }
        XCTAssertEqual(409, again.status)
        XCTAssertEqual("exists", again.code)
        let listed = try await api.panes().count
        XCTAssertEqual(2, listed)
    }

    func testS16_anAnswerNeedsAWriteGrantAndAChoiceTheQuestionOfferedAndAQuestionStillWaiting() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        let ask = try core.ask(core.paneId(), text: "deploy to staging?", "yes", "no")
        cleanups.append { ask.kill() }
        try await waitFor("the question listed with its choices") { try await api.panes().single().attention?.choices == ["yes", "no"] }
        // A read grant alone sees the question and cannot answer it.
        let reader = client(try core.token(write: nil))
        let offered = try await reader.inbox().single().attention?.choices
        XCTAssertEqual(["yes", "no"], offered)
        let e1 = await refusal(try await reader.answer(address, choice: "yes"))
        XCTAssertEqual(403, e1?.status)
        // A choice the question did not offer never reaches the asking process.
        let e2 = await refusal(try await api.answer(address, choice: "maybe"))
        XCTAssertEqual(400, e2?.status)
        XCTAssertEqual("bad_input", e2?.code)
        XCTAssertTrue(ask.alive)
        let still = try await api.panes().single().attention?.choices
        XCTAssertEqual(["yes", "no"], still)
        // The right one ends the ask with the choice on its stdout and clears the attention.
        try await api.answer(address, choice: "yes")
        let ended = ask.wait()
        XCTAssertEqual(0, ended.code)
        XCTAssertEqual("yes", ended.out)
        try await waitFor("attention cleared") { try await api.panes().single().attention == nil }
        let e3 = await refusal(try await api.answer(address, choice: "yes"))
        XCTAssertEqual(409, e3?.status)
        XCTAssertEqual("no_question", e3?.code)
        XCTAssertEqual("Nothing waits there any more", e3?.message)
        // A read-only pane cannot ask: the mark decides on the host.
        core.tmux("split-window", "-t", "work:0", "-h")
        try core.cli("expose", "--tmux-name", core.tmux, "-t", "work:0.1")
        let second = core.tmux("display-message", "-p", "-t", "work:0.1", "#{pane_id}")
        let refused = try core.ask(second, text: "deploy?", "yes", "no")
        cleanups.append { refused.kill() }
        XCTAssertEqual(1, refused.wait().code)
        let none = try await api.panes().allSatisfy { $0.attention == nil }
        XCTAssertTrue(none)
    }

    func testS16b_theInboxFollowsTheTokensReadGrants() async throws {
        let (api, _) = try setup()
        core.tmux("split-window", "-t", "work:0", "-h")
        try core.cli("expose", "--tmux-name", core.tmux, "-t", "work:0.1", "--write")
        let second = core.tmux("display-message", "-p", "-t", "work:0.1", "#{pane_id}")
        try core.notify("done", text: "finished", pane: second)
        let ask = try core.ask(core.paneId(), text: "deploy to staging?", "yes", "no")
        cleanups.append { ask.kill() }
        try await waitFor("both wait") { try await api.inbox().count == 2 }
        let narrow = client(try core.token(read: "\(testHost)/work/0.1", write: nil))
        let rows = try await narrow.inbox()
        XCTAssertEqual(["\(testHost)/work/0.1"], rows.map { $0.address })
        XCTAssertEqual("done", try rows.single().attention?.kind)
        let listed = try await narrow.panes()
        XCTAssertFalse(listed.contains { $0.attention?.choices.isEmpty == false })
    }

    func testF27_aQuestionsChoicesRideTheEventsTheInboxComesOldestFirstAndTheGateAnswersOnlyWhatWasOffered() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        let cursor = try await api.events(nil, wait: 0).next
        core.tmux("split-window", "-t", "work:0", "-h")
        try core.cli("expose", "--tmux-name", core.tmux, "-t", "work:0.1", "--write")
        let second = core.tmux("display-message", "-p", "-t", "work:0.1", "#{pane_id}")
        try core.notify("done", text: "finished", pane: second)
        // Attention is timed in seconds: the question must come a tick later to be the newer.
        try await pause(1_100)
        let ask = try core.ask(core.paneId(), text: "deploy to staging?", "yes", "no")
        cleanups.append { ask.kill() }
        try await waitFor("both wait") { try await api.inbox().count == 2 }
        let inbox = try await api.inbox()
        XCTAssertEqual(["\(testHost)/work/0.1", address], inbox.map { $0.address })
        XCTAssertEqual(["yes", "no"], inbox.last?.attention?.choices)
        var panes = try await api.panes()
        XCTAssertEqual(inbox.map { $0.address }, Inbox.waiting(panes).map { $0.address })
        let ev = try await api.events(cursor, wait: 0).events
        let q = try ev.single { $0.kind == "question" }
        XCTAssertEqual(["yes", "no"], q.choices)
        XCTAssertEqual("deploy to staging?", q.text)
        XCTAssertTrue(try ev.single { $0.kind == "done" }.choices.isEmpty)
        // The watch answers through the phone's gate, which takes only a choice the listing carries.
        let listed = Listed()
        let gate = WatchGate(apiFor: { _ in api }, panes: { listed.panes }, allowed: { true })
        listed.panes = try await api.panes()
        let a1 = await gate.answer("a1", address: address, choice: "later")
        XCTAssertEqual(WatchGate.refused, a1.error)
        listed.panes = try await api.panes()
        let a2 = await gate.answer("a2", address: "\(testHost)/work/0.1", choice: "yes")
        XCTAssertEqual(WatchGate.refused, a2.error)
        XCTAssertTrue(ask.alive)
        listed.panes = try await api.panes()
        let a3 = await gate.answer("a3", address: address, choice: "no")
        XCTAssertTrue(a3.ok)
        let ended = ask.wait()
        XCTAssertEqual(0, ended.code)
        XCTAssertEqual("no", ended.out)
        try await waitFor("the question gone") { try await api.inbox().count == 1 }
        let left = try await api.inbox().single().address
        XCTAssertEqual("\(testHost)/work/0.1", left)
        // The board carries the choices to the wrist while the question waits, and nothing after.
        panes = try await api.panes()
        let board = Board.rank(panes, at: 1, withText: true, status: quiet)
        XCTAssertTrue(board.rows.allSatisfy { $0.choices.isEmpty })
    }

    func testF20_anAdminReadsTheLogAndEndsASessionAndNoOneElseDoes() async throws {
        let (api, _) = try setup()
        let plain = try await api.isAdmin()
        XCTAssertFalse(plain)
        let calls: [() async throws -> Void] = [
            { _ = try await api.adminLog() }, { _ = try await api.adminClients() }, { try await api.endSession("Xq3kP0aZ") },
        ]
        for call in calls {
            let e = await refusal(try await call())
            XCTAssertEqual(403, e?.status)
            XCTAssertEqual("forbidden", e?.code)
        }
        let tok = try core.cli("hub", "token", "create", "--dir", core.hubDir.path, "--name", "owner", "--read", "*", "--admin")
        Env.secrets.add(tok)
        let admin = client(tok)
        let isAdmin = try await admin.isAdmin()
        XCTAssertTrue(isAdmin)
        let log = try await admin.adminLog()
        XCTAssertTrue(log.contains { $0.msg == "agent connected" && $0.attrs["host"] == testHost })
        XCTAssertTrue(log.contains { $0.msg == "admin refused" && $0.warning })
        XCTAssertFalse(log.contains { line in line.attrs.values.contains { $0.contains(tok) } })

        // A browser signs in with the first token; the admin sees it and ends it.
        let browser = try core.token()
        let signIn = try await Http.call("POST", "\(core.url)/v1/auth/token", headers: ["Content-Type": "application/json", "X-Muxway-Client": "web"],
                                         body: Data(#"{"token":"\#(browser)"}"#.utf8))
        XCTAssertEqual(204, signIn.status)
        let cookie = try XCTUnwrap(signIn.header("Set-Cookie")).before(";")
        Env.secrets.add(cookie.firstIndex(of: "=").map { String(cookie[cookie.index(after: $0)...]) } ?? cookie)
        let clients = try await admin.adminClients()
        XCTAssertTrue(clients.contains { $0.client == E2ETests.agent && !$0.endable })
        let session = try clients.single { $0.endable }
        XCTAssertEqual("web", session.client)
        XCTAssertEqual("phone", session.who)
        try await admin.endSession(session.id)
        let me = try await Http.call("GET", "\(core.url)/v1/me", headers: ["Cookie": cookie, "X-Muxway-Client": "web"])
        XCTAssertEqual(401, me.status)
        let after = try await admin.adminClients()
        XCTAssertFalse(after.contains { $0.endable })
        await assertInvalid(try await admin.endSession("../tokens/x"))
        await assertInvalid(try await admin.adminLog(501))
    }

    func testF20_theWatchGateAnswersAWaitingPaneWithEnterAndShowsTheTail() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        let listed = Listed()
        listed.allowed = false
        let gate = WatchGate(apiFor: { _ in api }, panes: { listed.panes }, allowed: { listed.allowed })
        try await api.type(address, text: "read -p 'Deploy to prod? (y/N) ' a; echo \"answer=$a\"")
        try await api.key(address, name: "Enter")
        try await waitPane("Deploy to prod?")
        try core.notify("question", text: "Deploy to prod?")
        try await waitFor("attention listed") { try await api.panes().contains { $0.attention != nil } }
        listed.panes = try await api.panes()
        let tail = await gate.read("r1", address: address, etag: "")
        XCTAssertEqual("", tail.error)
        let lines = try XCTUnwrap(tail.lines)
        XCTAssertTrue(lines.contains { $0.contains("Deploy to prod?") }, lines.joined(separator: "\n"))
        XCTAssertTrue(tail.writable)
        XCTAssertFalse(tail.transcriber)
        listed.panes = try await api.panes()
        let unchanged = await gate.read("r2", address: address, etag: tail.etag)
        XCTAssertNil(unchanged.lines)
        // Not allowed yet: nothing reaches the pane.
        listed.panes = try await api.panes()
        let t0 = await gate.text("t0", address: address, text: "y", heard: "", enter: true)
        XCTAssertEqual(WatchGate.notAllowed, t0.error)
        listed.panes = try await api.panes()
        let k0 = await gate.key("k0", address: address, key: "Enter")
        XCTAssertEqual(WatchGate.notAllowed, k0.error)
        XCTAssertFalse(core.pane().contains("answer=y"))
        listed.allowed = true
        listed.panes = try await api.panes()
        let k1 = await gate.key("k1", address: address, key: "F1")
        XCTAssertEqual(WatchGate.refused, k1.error)
        listed.panes = try await api.panes()
        let t1 = await gate.text("t1", address: address, text: "\u{07}", heard: "", enter: true)
        XCTAssertEqual(WatchGate.refused, t1.error)
        listed.panes = try await api.panes()
        let t2 = await gate.text("t2", address: address, text: "y", heard: "", enter: true)
        XCTAssertTrue(t2.ok)
        try await waitPane("answer=y")
        try await waitFor("attention cleared") { try await api.panes().allSatisfy { $0.attention == nil } }
        listed.panes = try await api.panes()
        let after = await gate.read("r3", address: address, etag: tail.etag)
        XCTAssertTrue(try XCTUnwrap(after.lines).contains { $0.contains("answer=y") })
    }

    func testF21_aClipHeardByTheHubIsTypedOnlyAsTheGateHeardIt() async throws {
        let stt = TinyServer { r in
            r.path == "/v1/audio/transcriptions" && r.method == "POST" ? json(200, #"{"text":"echo heard-on-the-wrist"}"#) : Response(404)
        }
        cleanups.append { stt.close() }
        let (api, _) = try setup(sttUrl: stt.url + "/v1/audio/transcriptions")
        let address = "\(testHost)/work/0.0"
        let listed = Listed()
        let gate = WatchGate(apiFor: { _ in api }, panes: { listed.panes }, allowed: { true })
        listed.panes = try await api.panes()
        let tail = await gate.read("r1", address: address, etag: "")
        XCTAssertTrue(tail.transcriber)
        let heard = await gate.transcribe("c1", wav: Clip.wav(Data(count: Clip.sampleRate * 2)))
        XCTAssertEqual("", heard.error)
        XCTAssertEqual("echo heard-on-the-wrist", heard.text)
        listed.panes = try await api.panes()
        let t0 = await gate.text("t0", address: address, text: "", heard: "c9", enter: true)
        XCTAssertEqual(WatchGate.refused, t0.error)
        listed.panes = try await api.panes()
        let t1 = await gate.text("t1", address: address, text: "", heard: "c1", enter: true)
        XCTAssertTrue(t1.ok)
        try await waitPane("heard-on-the-wrist")
        let short = await gate.transcribe("c2", wav: Clip.wav(Data(count: 100)))
        XCTAssertEqual(WatchGate.tooShort, short.error)
    }

    func testF22_aPaneAloneSizesItsWindowAndTmuxZoomsItOverItsSiblings() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        try await api.split(testHost, session: "work", window: 0, direction: "v")
        try await waitFor("two panes") { try await api.panes().count == 2 }
        XCTAssertFalse(core.zoomed())
        let fitted = try await api.resize(address, cols: 60, rows: 20, window: true, zoom: true).pane
        XCTAssertEqual(60, fitted.width)
        XCTAssertEqual(20, fitted.height)
        // Zoomed, the pane has the whole window: its sibling is not squeezed to make room.
        try await waitFor("tmux zooms the pane") { self.core.zoomed() }
        try await waitFor("the pane fills the window") { self.core.width() == 60 }
        try await api.release(address)
        try await waitFor("the window is unzoomed and back to its own size") { !self.core.zoomed() && self.core.width() != 60 }
    }

    func testF25_tilesThatAreEveryPaneOfAWindowFitItAsOneLaidOutAsTheTiles() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        try await api.split(testHost, session: "work", window: 0, direction: "h")
        try await waitFor("two panes") { try await api.panes().count == 2 }
        let ids = try await api.panes().map { $0.paneId }
        XCTAssertFalse(core.manual())
        XCTAssertTrue(core.layout().contains("{"), core.layout())
        // The phone stacks the two tiles: the host's window takes that shape at the tiles' exact sizes.
        let stacked = WindowLayout.Node.split(horizontal: false, children: [.leaf(index: 0), .leaf(index: 1)])
        let sizes = [WindowLayout.Size(cols: 60, rows: 20), WindowLayout.Size(cols: 60, rows: 15)]
        let exact = try WindowLayout.exact(stacked, sizes: sizes, ids: ids)
        XCTAssertEqual(60, exact.cols)
        XCTAssertEqual(36, exact.rows)
        // The tiles' fit means to move the panes, and says so to a host that lists move, as the
        // app does; to no other, whose hub may not know the field.
        let moves = try await api.hosts().single { $0.name == testHost }.move
        let r = try await api.resize(address, cols: exact.cols, rows: exact.rows, window: true, layout: exact.layout, move: moves)
        XCTAssertFalse(r.layoutDropped)
        XCTAssertEqual(60, r.pane.width)
        XCTAssertEqual(20, r.pane.height)
        try await waitFor("tmux stacks the panes") { self.core.layout().contains("[") }
        XCTAssertTrue(core.manual())
        XCTAssertEqual("60x20", core.size("work:0.0"))
        XCTAssertEqual("60x15", core.size("work:0.1"))
        // The tiles swapped: the panes move on the host, and the answer lists them at their new addresses.
        try await pause(1_100)
        let swapped = try WindowLayout.exact(stacked, sizes: sizes, ids: ids.reversed())
        let m = try await api.resize(address, cols: swapped.cols, rows: swapped.rows, window: true, layout: swapped.layout, move: moves)
        XCTAssertEqual(2, m.panes.count)
        XCTAssertEqual(ids.last, try m.panes.must { $0.address == address }.paneId)
        try await waitFor("the listing follows") { try await api.panes().first?.paneId == ids.last }
        // Released, the window is its clients' to size again (none here, so it keeps the size it
        // has); panes that were moved stay where they are.
        try await api.release(address)
        try await waitFor("the window is back to automatic sizing") { !self.core.manual() }
        XCTAssertTrue(core.layout().contains("["), core.layout())
    }

    /// Since the core's #481 (2026-12-08) a writer is told the pane's directory wherever it lies;
    /// listing it still needs the preview roots, and is refused outside them.
    func testS26_theDirectoryIsListedForWritersOnHostsWithRootsAndOnlyUnderThemWithNoNameAShellCannotTake() async throws {
        let (root, repo) = try repoUnderRoot()
        try writeFile(repo, "bad\u{07}name", "x\n")
        let (api, _) = try setup(preview: root)
        let address = "\(testHost)/work/0.0"
        try core.cdTo("work:0.0", repo)
        try await waitFor("cwd listed") { try await api.panes().single().cwd.map(canonical) == canonical(repo.path) }
        // A reader has no cwd and is refused; so is a writer of a read-only pane.
        let reader = client(try core.token(write: nil))
        let hidden = try await reader.panes().single().cwd
        XCTAssertNil(hidden)
        var refused = await code(try await reader.dir(address, etag: nil))
        XCTAssertEqual("read_only", refused)
        core.tmux("split-window", "-t", "work:0", "-v", "-c", repo.path)
        try core.cli("expose", "--tmux-name", core.tmux, "-t", "work:0.1")
        try await waitFor("two panes listed") { try await api.panes().count == 2 }
        let second = try await api.panes().must { $0.address == "\(testHost)/work/0.1" }.cwd
        XCTAssertNil(second)
        refused = await code(try await api.dir("\(testHost)/work/0.1", etag: nil))
        XCTAssertEqual("read_only", refused)
        // Names a shell cannot take whole, and the hidden ones, are not listed.
        let got = try await api.dir(address, etag: nil)
        let names = try XCTUnwrap(got).listing.entries.map { $0.name }
        XCTAssertFalse(names.contains { $0.hasPrefix("bad") }, "\(names)")
        XCTAssertFalse(names.contains(".git"), "\(names)")
        // Outside the roots the writer is still told where the pane stands, and the listing is
        // refused; without roots the same, and no dir flag. A reader is told nothing either way.
        let elsewhere = root.deletingLastPathComponent().appendingPathComponent("elsewhere/repo")
        try core.cdTo("work:0.0", elsewhere)
        try await waitFor("cwd outside the roots") { try await api.panes().must { $0.address == address }.cwd.map(canonical) == canonical(elsewhere.path) }
        refused = await code(try await api.dir(address, etag: nil))
        XCTAssertEqual("not_found", refused)
        let stillHidden = try await reader.panes().must { $0.address == address }.cwd
        XCTAssertNil(stillHidden)
        core.stop("agent")
        try core.startAgent()
        try await waitFor("no roots listed") { try await !api.hosts().single().dir }
        try core.cdTo("work:0.0", repo)
        try await waitFor("cwd without roots") { try await api.panes().must { $0.address == address }.cwd.map(canonical) == canonical(repo.path) }
        refused = await code(try await api.dir(address, etag: nil))
        XCTAssertEqual("not_found", refused)
    }

    func testF28_aWritersShellPaneCarriesItsDirectoryWhoseListingNamesTheEntriesAndFollowsACd() async throws {
        let (root, repo) = try repoUnderRoot()
        let (api, _) = try setup(preview: root)
        let address = "\(testHost)/work/0.0"
        let lists = try await api.hosts().single().dir
        XCTAssertTrue(lists)
        try core.cdTo("work:0.0", repo)
        // The pane had a directory before the cd (a writer is told it wherever it lies, the core's #481).
        try await waitFor("cwd listed") { try await api.panes().single().cwd.map(canonical) == canonical(repo.path) }
        let cwd = try await api.panes().single().cwd
        XCTAssertEqual(canonical(repo.path), canonical(try XCTUnwrap(cwd)))
        let got = try await api.dir(address, etag: nil)
        let (listing, etag) = try XCTUnwrap(got)
        XCTAssertEqual(canonical(repo.path), canonical(listing.path))
        let kinds = Dictionary(listing.entries.map { ($0.name, $0.kind) }, uniquingKeysWith: { _, new in new })
        XCTAssertEqual("dir", kinds["src"])
        XCTAssertEqual("file", kinds["notes.txt"])
        XCTAssertEqual("file", kinds["with space.txt"])
        XCTAssertFalse(listing.truncated)
        // The same again with the tag is no body.
        XCTAssertFalse(etag.isEmpty)
        let same = try await api.dir(address, etag: etag)
        XCTAssertNil(same)
        // The names on a screen, as the tile would find them, and what a tap on one types.
        let index = Names.index(listing.entries)
        XCTAssertEqual(["notes.txt", "src", "with space.txt"], Names.find("notes.txt  src  'with space.txt'", index: index).map { $0.name })
        XCTAssertEqual("cd -- 'src'", Names.lineFor("dir", name: "src", mode: .preview, command: ""))
        // A cd changes the directory, and the listing with it.
        try await api.type(address, text: "cd -- 'src'")
        try await api.key(address, name: "Enter")
        let src = canonical(repo.appendingPathComponent("src").path)
        try await waitFor("cwd follows") { try await api.panes().single().cwd.map { canonical($0) } == src }
        let moved = try await api.dir(address, etag: etag)
        let inside = try XCTUnwrap(moved).listing
        XCTAssertTrue(inside.entries.contains { $0.name == "a.go" && $0.kind == "file" })
    }

    func testF29_theGhostWordIsTheClientsDrawingAndReachesThePaneOnlyWhenTakenAsText() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        try await api.type(address, text: "echo one two")
        try await api.key(address, name: "Enter")
        try await waitPane("one two")
        let pool = Commands.remembered([], line: "echo one two")
        XCTAssertEqual(["echo one two"], pool)
        // Typed direct: the shadow follows the keys, and the ghost shows once the screen confirms it.
        var shadow: String? = ""
        try await api.type(address, text: "echo o")
        shadow = Suggest.nextShadow(shadow, b: .text("echo o"))
        try await waitPane("$ echo o")
        let pane = try await api.panes().single()
        let read = try await self.read(api, address, 50)
        let rows = read.content.rows.map { Ansi.plain($0) }
        let at = rows.count - (pane.height - read.trimmed) + pane.cursorY - 1
        guard rows.indices.contains(at) else { return XCTFail("no row \(at) among \(rows.count)") }
        let row = rows[at]
        XCTAssertTrue(row.hasSuffix("echo o"), row)
        XCTAssertEqual("ne two", Suggest.suggest(row, cursorX: pane.cursorX, shadow: shadow, pool: pool))
        // The host shows what was typed and nothing more: the ghost is the client's alone.
        XCTAssertEqual(1, core.pane().rows.filter { $0.contains("echo one two") }.count, core.pane())
        // Taken: ordinary text, then Enter runs the whole line.
        try await api.type(address, text: "ne two")
        try await api.key(address, name: "Enter")
        try await waitFor("the line ran twice") { self.core.pane().rows.filter { $0.trimmed == "one two" }.count == 2 }
        // The hub audits bytes, never the text.
        let log = Env.logs(method).appendingPathComponent("hub.log")
        func text() -> String { FileManager.default.contents(atPath: log.path).map { String(decoding: $0, as: UTF8.self) } ?? "" }
        try await waitFor("audit lines") { text().contains("text_bytes=6") }
        XCTAssertFalse(text().contains("one two"))
    }

    private func repoUnderRoot() throws -> (URL, URL) {
        let base = tempDir("mxw-git-")
        cleanups.append { try? FileManager.default.removeItem(at: base) }
        let root = base.appendingPathComponent("work")
        let repo = root.appendingPathComponent("repo")
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        try gitRepo(repo)
        let outside = base.appendingPathComponent("elsewhere/repo")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try gitRepo(outside)
        return (root, repo)
    }

    func testS15_theRepositoryIsForWritersOnHostsWithRootsAndOnlyUnderThem() async throws {
        let (root, repo) = try repoUnderRoot()
        let (api, _) = try setup(preview: root)
        let address = "\(testHost)/work/0.0"
        try core.cdTo("work:0.0", repo.appendingPathComponent("src"))
        // A reader gets nothing, nor does a writer of a read-only pane.
        let reader = client(try core.token(write: nil))
        var refused = await code(try await reader.git(address))
        XCTAssertEqual("read_only", refused)
        core.tmux("split-window", "-t", "work:0", "-v")
        try core.cli("expose", "--tmux-name", core.tmux, "-t", "work:0.1")
        try await waitFor("two panes listed") { try await api.panes().count == 2 }
        refused = await code(try await api.git("\(testHost)/work/0.1"))
        XCTAssertEqual("read_only", refused)
        // Outside the roots, one refusal for everything; a path the status did not list is nothing too.
        try core.cdTo("work:0.0", root.deletingLastPathComponent().appendingPathComponent("elsewhere/repo"))
        refused = await code(try await api.git(address))
        XCTAssertEqual("not_found", refused)
        try core.cdTo("work:0.0", repo.appendingPathComponent("src"))
        try await waitFor("the repository again") { (try? await api.git(address)) != nil }
        refused = await code(try await api.gitDiff(address, path: "src/same.go"))
        XCTAssertEqual("not_found", refused)
        refused = await code(try await api.gitDiff(address, path: "../elsewhere/repo/src/a.go"))
        XCTAssertEqual("not_found", refused)
        await assertInvalid(try await api.gitDiff(address, path: "src/a.go\u{07}"))
        // No roots: the host answers as a host without git.
        core.stop("agent")
        try core.startAgent()
        try await waitFor("no roots listed") { try await !api.hosts().single().preview }
        refused = await code(try await api.git(address))
        XCTAssertEqual("not_found", refused)
    }

    func testF26_theRepositorysChangesAreListedAndADiffComesBackAsText() async throws {
        let (root, repo) = try repoUnderRoot()
        let (api, _) = try setup(preview: root)
        let address = "\(testHost)/work/0.0"
        let previews = try await api.hosts().single().preview
        XCTAssertTrue(previews)
        try core.cdTo("work:0.0", repo.appendingPathComponent("src"))
        let c = try await api.git(address)
        XCTAssertEqual("repo", c.repo)
        XCTAssertEqual("main", c.branch)
        let byPath = Dictionary(c.entries.map { ($0.path, $0) }, uniquingKeysWith: { _, new in new })
        XCTAssertEqual("modified", byPath["src/a.go"]?.kind)
        XCTAssertEqual("added", byPath["src/new.go"]?.kind)
        XCTAssertEqual(true, byPath["src/new.go"]?.staged)
        XCTAssertEqual("renamed", byPath["src/moved.go"]?.kind)
        XCTAssertEqual("src/old.go", byPath["src/moved.go"]?.from)
        XCTAssertEqual("deleted", byPath["src/gone.go"]?.kind)
        XCTAssertEqual("untracked", byPath["notes.txt"]?.kind)
        XCTAssertEqual("untracked", byPath["with space.txt"]?.kind)
        XCTAssertEqual("+3 ~2 −1", Changes.summary(Changes.counts(c.entries)))
        let tree = Changes.tree(c.entries)
        XCTAssertEqual(["src"], tree.dirs.map { $0.name })
        let d = try await api.gitDiff(address, path: "src/a.go")
        XCTAssertFalse(d.binary)
        XCTAssertTrue(d.diff.rows.contains("+func A() {}"), d.diff)
        let refused = await code(try await api.gitDiff(address, path: "notes.txt"))
        XCTAssertEqual("not_found", refused)
    }

    func testS13_closingAPaneNeedsTheAgentsFlagAWriteGrantAndAWritablePane() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        let closes = try await api.hosts().single().close
        XCTAssertFalse(closes, "the agent does not close panes")
        let refused = await refusal(try await api.closePane(address))
        XCTAssertEqual(404, refused?.status)
        XCTAssertEqual("not_found", refused?.code)
        let listed = try await api.panes().count
        XCTAssertEqual(1, listed)
    }

    func testS13b_aPaneClosesWhereTheAgentAllowsItAndNotForAReadOnlyToken() async throws {
        let (api, _) = try setup(allowClose: true)
        let closes = try await api.hosts().single().close
        XCTAssertTrue(closes, "the agent closes panes")
        let made = try await api.split(testHost, session: "work", window: 0, direction: "v")
        try await waitFor("two panes") { try await api.panes().count == 2 }
        let reader = client(try core.token(write: nil))
        let readOnly = await refusal(try await reader.closePane(made.address))
        XCTAssertEqual(403, readOnly?.status)
        XCTAssertEqual("read_only", readOnly?.code)
        let listed = try await api.panes().count
        XCTAssertEqual(2, listed)
        // The creation rate limit is shared, so the split just made is let go of first.
        try await pause(2_100)
        try await api.closePane(made.address)
        try await waitFor("the pane is gone from the host") { self.core.tmux("list-panes", "-t", "work", "-F", "#{pane_id}").rows.count == 1 }
        try await waitFor("and from the listing") { try await api.panes().count == 1 }
    }

    func testS14_filesNeedAnInboxAWriteGrantAndAWritablePane() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        // No --inbox: the probe says no, a file is not found, and no inbox directory appears.
        var takes = try await api.takesFiles(address)
        XCTAssertFalse(takes)
        let none = await refusal(try await api.sendFile(address, data: png, type: "image/png"))
        XCTAssertEqual(404, none?.status)
        XCTAssertEqual("not_found", none?.code)
        XCTAssertFalse(FileManager.default.fileExists(atPath: core.inbox.path), "an inbox without --inbox")
        core.stop("agent")
        try core.startAgent(inbox: true)
        takes = try await api.takesFiles(address)
        XCTAssertTrue(takes)
        // A read-only token sees no button and is refused.
        let reader = client(try core.token(write: nil))
        takes = try await reader.takesFiles(address)
        XCTAssertFalse(takes)
        let ro = await refusal(try await reader.sendFile(address, data: png, type: "image/png"))
        XCTAssertEqual(403, ro?.status)
        XCTAssertEqual("read_only", ro?.code)
        // A pane marked read only is refused even with a write grant.
        core.tmux("split-window", "-t", "work:0", "-v")
        try core.cli("expose", "--tmux-name", core.tmux, "-t", "work:0.1")
        try await waitFor("two panes listed") { try await api.panes().count == 2 }
        takes = try await api.takesFiles("\(testHost)/work/0.1")
        XCTAssertFalse(takes)
        var refused = await code(try await api.sendFile("\(testHost)/work/0.1", data: png, type: "image/png"))
        XCTAssertEqual("read_only", refused)
        refused = await code(try await api.sendFile("\(testHost)/work/7.0", data: png, type: "image/png"))
        XCTAssertEqual("not_found", refused)
        XCTAssertEqual(0, inboxFiles().count)
        // The token never travels in the body or the URL of an upload.
        let up = relay.seen.filter { $0.method == "POST" && $0.path.hasSuffix("/files") }
        XCTAssertFalse(up.isEmpty)
        for r in up { XCTAssertTrue(r.headers["content-type"]?.hasPrefix("multipart/form-data; boundary=") == true) }
    }

    func testS14b_aFileMustBeWhatItsTypeSaysAndOneGoesEveryTwoSeconds() async throws {
        let (api, _) = try setup(inbox: true)
        let address = "\(testHost)/work/0.0"
        let lie = await refusal(try await api.sendFile(address, data: Data("\u{7f}ELF not a picture".utf8), type: "image/png"))
        XCTAssertEqual(415, lie?.status)
        XCTAssertEqual("unsupported", lie?.code)
        XCTAssertEqual("Not a type the host takes", lie?.message)
        let control = await code(try await api.sendFile(address, data: Data("red \u{1b}[31m text".utf8), type: "text/plain"))
        XCTAssertEqual("unsupported", control)
        XCTAssertEqual(0, inboxFiles().count)
        // The hub takes one file every two seconds per token; a refused one costs no slot.
        _ = try await api.sendFile(address, data: Data("one\n".utf8), type: "text/plain")
        let fast = await refusal(try await api.sendFile(address, data: Data("two\n".utf8), type: "text/plain"))
        XCTAssertEqual(429, fast?.status)
        XCTAssertEqual("rate_limited", fast?.code)
        try await pause(2_100)
        _ = try await api.sendFile(address, data: Data("three\n".utf8), type: "text/plain")
        XCTAssertEqual(2, inboxFiles().count)
        // Over the cap, the client refuses before any request.
        let before = relay.seen.count
        await assertInvalid(try await api.sendFile(address, data: Data(count: Files.maxBytes + 1), type: "text/plain"))
        await assertInvalid(try await api.sendFile(address, data: png, type: "image/svg+xml"))
        XCTAssertEqual(before, relay.seen.count)
    }

    func testF24_aPngLandsInTheInboxAndItsPathComesBackForTheLine() async throws {
        let (api, _) = try setup(inbox: true)
        let address = "\(testHost)/work/0.0"
        let takes = try await api.takesFiles(address)
        XCTAssertTrue(takes)
        let sent = try await api.sendFile(address, data: png, type: "image/png")
        XCTAssertEqual(Int64(png.count), sent.bytes)
        let f = URL(fileURLWithPath: sent.path)
        XCTAssertEqual(canonical(core.inbox.path), canonical(f.deletingLastPathComponent().path))
        XCTAssertTrue(Rx("^[0-9]{8}-[0-9]{6}-[a-z0-9]{6}\\.png$").matches(f.lastPathComponent), f.lastPathComponent)
        XCTAssertEqual(png, FileManager.default.contents(atPath: f.path))
        let mode = (try FileManager.default.attributesOfItem(atPath: f.path)[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(0o600, mode)
        // What the line shows afterwards: the path after what was typed, a space after it.
        XCTAssertEqual("what is wrong in \(sent.path) ", Files.onLine("what is wrong in", path: sent.path))
        // Nothing was typed into the pane.
        try await pause(300)
        XCTAssertFalse(core.pane().contains("inbox"))
        try await pause(2_100)
        let text = try await api.sendFile(address, data: Data("{\"a\": 1}".utf8), type: "application/json")
        XCTAssertTrue(text.path.hasSuffix(".json"))
        XCTAssertEqual(2, inboxFiles().count)
    }

    func testF23_theKeyboardsKeysReachThePaneAsTheHostTakesThem() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        let keys = try await api.hosts().single().keys
        XCTAssertEqual(2, keys)
        // What the board sends for a few taps: text, then Ctrl latched and U kills the line.
        var s = Keyboard.State()
        func tap(_ label: String) async throws {
            let cap = try Keyboard.caps.must { $0.label == label }
            let r = Keyboard.press(cap.act, s: s, grammar: true)
            s = r.state
            switch r.send {
            case .text(let text)?: try await api.type(address, text: text)
            case .key(let name)?: try await api.key(address, name: name)
            case nil: break
            }
        }
        try await api.type(address, text: "echo gone")
        try await tap("Ctrl")
        try await tap("U")
        for c in "echo kbd" { try await tap(c == " " ? "Space" : String(c).uppercased()) }
        try await tap("Enter ⏎")
        try await waitPane("kbd")
        XCTAssertFalse(core.pane().contains("gone"))
        // A chord the earlier list never had goes through too.
        try await api.key(address, name: "C-M-Delete")
    }

    func testS30_namingNeedsAWriteGrantAndAWellFormedNameNoOtherPaneHas() async throws {
        let (api, tok) = try setup()
        let address = "\(testHost)/work/0.0"
        let renames = try await api.hosts().single().rename
        XCTAssertTrue(renames, "the agent names panes")
        let reader = client(try core.token(write: nil))
        let readOnly = await refusal(try await reader.rename(address, alias: "review"))
        XCTAssertEqual(403, readOnly?.status)
        XCTAssertEqual("read_only", readOnly?.code)
        // The phone refuses what the hub would before any request leaves it.
        for bad in ["Review", "a b", String(repeating: "a", count: 33), "../x", "$(id)"] {
            await assertInvalid(try await api.rename(address, alias: bad))
        }
        // A raw client sending them gets the hub's refusal, and nothing reaches tmux.
        for bad in ["\"Review\"", "\"a b\"", "\"$(id)\"", "\"\(String(repeating: "a", count: 33))\"", "1"] {
            let status = try await post(tok, address, "{\"alias\":\(bad)}", op: "alias")
            XCTAssertEqual(400, status, bad)
        }
        var alias = try await api.panes().single().alias
        XCTAssertEqual("", alias)
        // A name another pane of the host has is refused, so a grant by alias cannot be shadowed.
        let made = try await api.split(testHost, session: "work", window: 0, direction: "v")
        try await waitFor("two panes") { try await api.panes().count == 2 }
        alias = try await api.rename(made.address, alias: "review").alias
        XCTAssertEqual("review", alias)
        let taken = await refusal(try await api.rename(address, alias: "review"))
        XCTAssertEqual(409, taken?.status)
        XCTAssertEqual("alias_taken", taken?.code)
        alias = try await api.panes().must { $0.address == address }.alias
        XCTAssertEqual("", alias)
    }

    func testS30b_aReadOnlyPaneIsNotNamedEvenWithAWriteGrant() async throws {
        let (api, _) = try setup(expose: nil)
        let refused = await refusal(try await api.rename("\(testHost)/work/0.0", alias: "review"))
        XCTAssertEqual(403, refused?.status)
        XCTAssertEqual("read_only", refused?.code)
        let alias = try await api.panes().single().alias
        XCTAssertEqual("", alias)
    }

    func testF31_aNamedPaneGoesByItsAliasAndAnyProgramUnderARootCarriesItsFolder() async throws {
        let (root, repo) = try repoUnderRoot()
        let (api, _) = try setup(preview: root)
        let address = "\(testHost)/work/0.0"
        var alias = try await api.rename(address, alias: "review").alias
        XCTAssertEqual("review", alias)
        try await waitFor("the listing names it") { try await api.panes().single().alias == "review" }
        let listed = try await api.panes().single()
        XCTAssertEqual("review", listed.tab)
        XCTAssertTrue(listed.name.hasPrefix("review · bash"), listed.name)
        // The alias is an address.
        let byAlias = try await read(api, "\(testHost)/@review", 24)
        XCTAssertEqual(address, byAlias.pane.address)
        // A program that is no shell keeps the folder for a writer, as the header shows it.
        try core.cdTo("work:0.0", repo)
        try await api.type(address, text: "cat")
        try await api.key(address, name: "Enter")
        try await waitFor("cat running") { self.core.command() == "cat" }
        try await waitFor("cwd listed") { try await api.panes().single().cwd != nil }
        let inCat = try await api.panes().single()
        XCTAssertEqual("cat", inCat.command)
        XCTAssertEqual(canonical(repo.path), canonical(try XCTUnwrap(inCat.cwd)))
        XCTAssertEqual("repo", Lens.folder(inCat))
        try await api.key(address, name: "C-c")
        // Empty takes the name away.
        alias = try await api.rename(address, alias: "").alias
        XCTAssertEqual("", alias)
        try await waitFor("unnamed") { try await api.panes().single().alias.isEmpty }
        let tab = try await api.panes().single().tab
        XCTAssertEqual("bash · test-pane", tab)
    }

    func testS32_parkingNeedsAWriteGrantAndOneBoolean() async throws {
        let (api, tok) = try setup()
        let address = "\(testHost)/work/0.0"
        let parks = try await api.hosts().single().later
        XCTAssertTrue(parks, "the agent parks panes")
        let reader = client(try core.token(write: nil))
        let readOnly = await refusal(try await reader.later(address, on: true))
        XCTAssertEqual(403, readOnly?.status)
        XCTAssertEqual("read_only", readOnly?.code)
        // A raw client sending anything but one boolean gets the hub's refusal.
        for bad in [#"{"later":"yes"}"#, #"{"later":true,"text":"x"}"#, "{}", "[]"] {
            let status = try await post(tok, address, bad, op: "later")
            XCTAssertEqual(400, status, bad)
        }
        let listed = try await api.panes().single()
        XCTAssertFalse(listed.later)
        XCTAssertEqual(0, listed.laterAt)
        XCTAssertEqual(Lens.Status.quiet, Lens.status(listed, lastKind: nil, changed: false))
    }

    func testS32b_aReadOnlyPaneIsNotParkedEvenWithAWriteGrant() async throws {
        let (api, _) = try setup(expose: nil)
        let refused = await refusal(try await api.later("\(testHost)/work/0.0", on: true))
        XCTAssertEqual(403, refused?.status)
        XCTAssertEqual("read_only", refused?.code)
        let later = try await api.panes().single().later
        XCTAssertFalse(later)
    }

    func testF33_aParkedPaneIsLaterEverywhereComesLastInTheInboxAndWakesWhenItsOwnerComesBack() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        func here() async throws -> Pane { try await api.panes().must { $0.address == address } }
        try core.notify("done", text: "finished")
        try await waitFor("attention listed") { try await api.panes().single().attention?.kind == "done" }
        let before = now() - 1
        try await api.later(address, on: true)
        try await waitFor("parked in the listing") { try await api.panes().single().later }
        let parked = try await api.panes().single()
        XCTAssertTrue(parked.laterAt >= before)
        XCTAssertEqual("done", parked.attention?.kind)
        // The lens says later over the notification; the board counts it as done, with the mark.
        XCTAssertEqual(Lens.Status.later, Lens.status(parked, lastKind: "working", changed: true))
        XCTAssertEqual("☾", Lens.glyph(.later, "done"))
        let board = Board.rank([parked], at: 1, withText: true, status: quiet)
        let only = try board.rows.single()
        XCTAssertEqual(Board.quiet, only.state)
        XCTAssertTrue(only.later)
        XCTAssertEqual("☾", only.glyph)
        XCTAssertEqual("", only.text)
        XCTAssertEqual(0, board.waiting)
        XCTAssertEqual(board, Board.parse(board.json()))
        // A second pane with a question comes before the parked one in the inbox, whatever their ages.
        core.tmux("split-window", "-t", "work:0", "-h")
        try core.cli("expose", "--tmux-name", core.tmux, "-t", "work:0.1", "--write")
        try await waitFor("two panes listed") { try await api.panes().count == 2 }
        let second = core.tmux("display-message", "-p", "-t", "work:0.1", "#{pane_id}").trimmed
        try core.notify("question", text: "deploy to staging?", pane: second)
        try await waitFor("both in the inbox") { try await api.inbox().count == 2 }
        let inbox = try await api.inbox()
        XCTAssertEqual(["\(testHost)/work/0.1", address], inbox.map { $0.address })
        XCTAssertEqual(true, inbox.last?.later)
        var panes = try await api.panes()
        XCTAssertEqual(inbox.map { $0.address }, Inbox.waiting(panes).map { $0.address })
        XCTAssertEqual("\(testHost)/work/0.1", Inbox.oldest(inbox)?.address)
        // A notification arriving while parked leaves it parked, with the new kind underneath.
        try core.notify("permission", text: "Claude needs your permission")
        try await waitFor("the new kind listed") { try await here().attention?.kind == "permission" }
        var mine = try await here()
        XCTAssertTrue(mine.later)
        // The watch wakes it through the gate; typing into it wakes it again after a second parking.
        let listed = Listed()
        let gate = WatchGate(apiFor: { _ in api }, panes: { listed.panes }, allowed: { true })
        listed.panes = try await api.panes()
        let woken = await gate.later("l1", address: address, on: false)
        XCTAssertTrue(woken.ok)
        try await waitFor("awake") { try await !here().later }
        mine = try await here()
        XCTAssertEqual(Lens.Status.waiting, Lens.status(mine, lastKind: nil, changed: false))
        try await api.later(address, on: true)
        try await waitFor("parked again") { try await here().later }
        try await api.type(address, text: "echo back")
        try await api.key(address, name: "Enter")
        try await waitFor("woken by input") { try await !here().later }
        mine = try await here()
        XCTAssertNil(mine.attention)
        panes = try await api.panes()
        XCTAssertEqual(0, Inbox.waiting(panes).filter { $0.address == address }.count)
    }

    func testS34_mailNeedsAWriteGrantSaneTextAndAMailboxOneMayRead() async throws {
        let (api, tok) = try setup()
        let address = "\(testHost)/work/0.0"
        let mails = try await api.hosts().single().mail
        XCTAssertTrue(mails, "the agent holds mail")
        let reader = client(try core.token(write: nil))
        let readOnly = await refusal(try await reader.mail(address, text: "hello"))
        XCTAssertEqual(403, readOnly?.status)
        XCTAssertEqual("read_only", readOnly?.code)
        // A raw client sending nothing, a control character, too much, or no text gets the hub's refusal.
        let long = String(repeating: "x", count: 4001)
        for bad in [#"{"text":""}"#, #"{"text":"a\u0007b"}"#, #"{"text":"\#(long)"}"#, "{}"] {
            let status = try await post(tok, address, bad, op: "mail")
            XCTAssertEqual(400, status, String(bad.prefix(24)))
        }
        // The client refuses the same before anything leaves the phone.
        for bad in ["", "\u{07}", long] { await assertInvalid(try await api.mail(address, text: bad)) }
        let mail = try await api.panes().single().mail
        XCTAssertNil(mail)
        let box = try await api.mailbox(address)
        XCTAssertTrue(box.isEmpty)
        let talk = try await api.talk()
        XCTAssertTrue(talk.isEmpty)
        // A reader whose grant names another pane: this pane's mailbox is not found, as the pane itself is not.
        let other = client(try core.token(read: "\(testHost)/other/*", write: nil))
        let listed = try await other.panes()
        XCTAssertTrue(listed.isEmpty)
        let missing = await refusal(try await other.mailbox(address))
        XCTAssertEqual(404, missing?.status)
        XCTAssertEqual("not_found", missing?.code)
    }

    func testS34b_aReadOnlyPaneTakesNoMailEvenWithAWriteGrant() async throws {
        let (api, _) = try setup(expose: nil)
        let refused = await refusal(try await api.mail("\(testHost)/work/0.0", text: "hello"))
        XCTAssertEqual(403, refused?.status)
        XCTAssertEqual("read_only", refused?.code)
        let mail = try await api.panes().single().mail
        XCTAssertNil(mail)
    }

    func testF35_theMailSheetsRowsMergeTheMailboxAndTheFeedAndTheProcessReadsItsMail() async throws {
        let (api, tok) = try setup()
        let a = "\(testHost)/work/0.0"
        core.tmux("split-window", "-t", "work:0", "-h")
        try core.cli("expose", "--tmux-name", core.tmux, "-t", "work:0.1", "--write")
        try await waitFor("two panes listed") { try await api.panes().count == 2 }
        let b = "\(testHost)/work/0.1"
        let idA = core.paneId()
        let idB = core.tmux("display-message", "-p", "-t", "work:0.1", "#{pane_id}").trimmed
        // The owner mails A from the phone: no origin, so the letter is from you, and nothing is typed.
        let id = try await api.mail(a, text: "run the tests on the branch")
        XCTAssertTrue(id > 0)
        try await waitFor("the count listed") { try await api.panes().must { $0.address == a }.mail?.unread == 1 }
        let box = try await api.mailbox(a)
        XCTAssertEqual(1, box.count)
        let letter = try XCTUnwrap(box.first)
        XCTAssertEqual(id, letter.id)
        XCTAssertNil(letter.from)
        XCTAssertEqual("phone", letter.actor)
        XCTAssertTrue(letter.unread)
        XCTAssertEqual("run the tests on the branch", letter.text)
        XCTAssertFalse(core.pane().contains("run the tests"))
        let feed = try await api.talk()
        XCTAssertEqual(1, feed.count)
        let entry = try XCTUnwrap(feed.first)
        XCTAssertEqual("mail", entry.kind)
        XCTAssertNil(entry.from)
        XCTAssertEqual(a, entry.to.address)
        XCTAssertEqual(id, entry.id)
        let paneA = try await api.panes().must { $0.address == a }
        let paneB = try await api.panes().must { $0.address == b }
        var rows = MailRows.rows(paneA, box: box, feed: feed, partnerBoxes: [:])
        XCTAssertEqual(1, rows.count)
        let first = try XCTUnwrap(rows.first)
        XCTAssertFalse(first.out)
        XCTAssertNil(first.who)
        XCTAssertEqual(true, first.unread)
        XCTAssertFalse(first.yours)
        // B mails A from its shell, as an agent would: the origin is B.
        let out = try core.client(tok, pane: idB, "mail", a, "tests green, two warnings", "--agent-dir", core.agentDir.path)
        XCTAssertTrue(out.hasPrefix("mail "), out)
        try await waitFor("two letters") { try await api.mailbox(a).count == 2 }
        let boxA = try await api.mailbox(a)
        XCTAssertEqual(b, boxA.last?.from?.address)
        XCTAssertEqual(idB, boxA.last?.from?.paneId)
        try await waitFor("two entries") { try await api.talk().count == 2 }
        let feed2 = try await api.talk()
        XCTAssertEqual(b, feed2.last?.from?.address)
        // A's rows: two in, the second from B. B's rows: the owner's mail to A, since A is of the
        // conversation, then B's own to A, whole from A's box and unread there.
        rows = MailRows.rows(paneA, box: boxA, feed: feed2, partnerBoxes: [:])
        XCTAssertEqual([false, false], rows.map { $0.out })
        XCTAssertEqual(b, rows.last?.who?.address)
        let boxB = try await api.mailbox(b)
        let all = try await api.panes()
        XCTAssertEqual([a], MailRows.sentTo(paneB, box: boxB, feed: feed2, listed: all))
        let rowsB = MailRows.rows(paneB, box: boxB, feed: feed2, partnerBoxes: [a: boxA])
        XCTAssertEqual(2, rowsB.count)
        guard rowsB.count == 2 else { return }
        XCTAssertTrue(rowsB[0].yours)
        XCTAssertEqual(a, rowsB[0].who?.address)
        XCTAssertTrue(rowsB[1].out)
        XCTAssertFalse(rowsB[1].yours)
        XCTAssertEqual(a, rowsB[1].who?.address)
        XCTAssertEqual("tests green, two warnings", rowsB[1].text)
        XCTAssertFalse(rowsB[1].cut)
        XCTAssertEqual(true, rowsB[1].unread)
        XCTAssertEqual([a], MailRows.partners(rowsB, self: b))
        // Without A's box the excerpt stands and nobody knows whether it was read.
        let alone = MailRows.rows(paneB, box: boxB, feed: feed2, partnerBoxes: [:])
        XCTAssertEqual(2, alone.count)
        XCTAssertNil(alone.last?.unread)
        // A token that reads A alone sees B's letter without its origin, and no feed entry for it.
        let narrow = client(try core.token(read: a, write: nil))
        let seen = try await narrow.mailbox(a)
        XCTAssertEqual(2, seen.count)
        XCTAssertNil(seen.last?.from)
        let heard = try await narrow.talk().map { $0.id }
        XCTAssertEqual([id], heard)
        // The process in A reads its mail: the count clears, the letters say read, the rows too.
        let read = try core.readMail(idA)
        XCTAssertTrue(read.contains("run the tests on the branch") && read.contains("tests green"), read)
        try await waitFor("the count cleared") { try await api.panes().must { $0.address == a }.mail == nil }
        let readBox = try await api.mailbox(a)
        XCTAssertFalse(readBox.contains { $0.unread })
        let readFeed = try await api.talk()
        XCTAssertEqual([false, false], MailRows.rows(paneA, box: readBox, feed: readFeed, partnerBoxes: [:]).map { $0.unread })
        // The messages count: everything is new until looked at, nothing after.
        XCTAssertEqual(2, Feed.unseen(feed2, seen: [:]))
        XCTAssertEqual(0, Feed.unseen(feed2, seen: Feed.seen(feed2, seen: [:])))
    }

    func testS36_sharingNeedsAWriteGrantAndSaneInput() async throws {
        let (api, tok) = try setup()
        let address = "\(testHost)/work/0.0"
        let reader = client(try core.token(write: nil))
        let refused = await refusal(try await reader.share(address, ttl: 3600, password: "aaaa-bbbb-2222"))
        XCTAssertEqual(403, refused?.status)
        XCTAssertEqual("read_only", refused?.code)
        // A raw client with a lifetime outside the range or a password the hub does not take.
        for bad in [#"{"ttl":59}"#, #"{"ttl":604801}"#, #"{"password":"seven77"}"#, #"{"password":"with\tab-in-it"}"#] {
            let status = try await post(tok, address, bad, op: "shares")
            XCTAssertEqual(400, status, bad)
        }
        // The client refuses the same before anything leaves the phone, and a path only in the id's alphabet.
        await assertInvalid(try await api.share(address, ttl: 59, password: "aaaa-bbbb-2222"))
        await assertInvalid(try await api.share(address, ttl: 604801, password: "aaaa-bbbb-2222"))
        await assertInvalid(try await api.share(address, ttl: 3600, password: "seven77"))
        await assertInvalid(try await api.share(address, ttl: 3600, password: "with\tab-in-it"))
        await assertInvalid(try await api.revokeShare("../admin"))
        let shares = try await api.shares()
        XCTAssertTrue(shares.isEmpty)
        let shared = try await api.panes().single().shared
        XCTAssertEqual(0, shared)
        // A share that is not this token's is not found, as a wrong id is.
        let gone = await refusal(try await api.revokeShare("nothing-here"))
        XCTAssertEqual(404, gone?.status)
    }

    func testS36b_aReadOnlyPaneIsNotSharedEvenWithAWriteGrant() async throws {
        let (api, _) = try setup(expose: nil)
        let refused = await refusal(try await api.share("\(testHost)/work/0.0", ttl: 3600, password: "aaaa-bbbb-2222"))
        XCTAssertEqual(403, refused?.status)
        XCTAssertEqual("read_only", refused?.code)
        let shares = try await api.shares()
        XCTAssertTrue(shares.isEmpty)
    }

    func testF37_aShareIsMadeOnceCountedForTheSharerAloneOpenedWithItsPasswordAndRevoked() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        let password = Shares.suggest()
        Env.secrets.add(password)
        XCTAssertTrue(Rx("^[a-z2-7]{4}-[a-z2-7]{4}-[a-z2-7]{4}$").matches(password), "the suggested password's shape")
        let before = now()
        let s = try await api.share(address, ttl: 3600, password: password)
        XCTAssertTrue(s.url.hasPrefix("\(core.url)/s/"), s.url)
        XCTAssertTrue(s.password == password, "the share's password is the one given")
        XCTAssertTrue((before + 3500...before + 3700).contains(s.expires))
        XCTAssertEqual(testHost, s.host)
        XCTAssertEqual(core.paneId(), s.paneId)
        XCTAssertEqual(address, s.address)
        // The sharer's listing counts it; another writer's does not, nor does it see the share.
        try await waitFor("shared in the listing") { try await api.panes().single().shared == 1 }
        let other = client(try core.token())
        let othersCount = try await other.panes().single().shared
        XCTAssertEqual(0, othersCount)
        let othersShares = try await other.shares()
        XCTAssertTrue(othersShares.isEmpty)
        let listed = try await api.shares()
        XCTAssertEqual([s.id], listed.map { $0.id })
        XCTAssertEqual("", listed.first?.password)
        XCTAssertEqual(0, listed.first?.watching)
        let pane = try await api.panes().single()
        XCTAssertEqual([s.id], Shares.of(listed, pane: pane).map { $0.id })
        // The link is live; the password opens it for an observer, a wrong one does not; a watcher is counted.
        var seen = try await observer("GET", "/v1/share/\(s.id)")
        XCTAssertEqual(200, seen.status)
        seen = try await observer("POST", "/v1/share/\(s.id)/open", body: #"{"password":"wrong-password-1"}"#)
        XCTAssertEqual(401, seen.status)
        let opened = try await observer("POST", "/v1/share/\(s.id)/open", body: #"{"password":"\#(password)"}"#)
        XCTAssertEqual(204, opened.status)
        XCTAssertNotNil(opened.cookie)
        if let cookie = opened.cookie { Env.secrets.add(cookie) }
        seen = try await observer("GET", "/v1/share/\(s.id)/pane?lines=50", cookie: opened.cookie)
        XCTAssertEqual(200, seen.status)
        try await waitFor("one watching") { try await api.shares().single().watching == 1 }
        // Revoked: gone for the sharer, the listing, the observer and a second revoke.
        try await api.revokeShare(s.id)
        let left = try await api.shares()
        XCTAssertTrue(left.isEmpty)
        try await waitFor("the count gone") { try await api.panes().single().shared == 0 }
        seen = try await observer("GET", "/v1/share/\(s.id)")
        XCTAssertEqual(404, seen.status)
        seen = try await observer("GET", "/v1/share/\(s.id)/pane?lines=50", cookie: opened.cookie)
        XCTAssertTrue([401, 404].contains(seen.status))
        let gone = await refusal(try await api.revokeShare(s.id))
        XCTAssertEqual(404, gone?.status)
    }

    /// A multipart upload as a hostile or odd client would send it, with its own file name: the status and the body.
    private func postFile(_ tok: String, _ address: String, filename: String, type: String, data: Data) async throws -> (status: Int, body: String) {
        let boundary = "e2eboundary0123456789"
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\nContent-Type: \(type)\r\n\r\n".utf8)
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let a = try await Http.call("POST", "\(core.url)/v1/panes/\(address)/files",
                                    headers: ["Authorization": "Bearer \(tok)", "Content-Type": "multipart/form-data; boundary=\(boundary)"], body: body)
        return (a.status, a.text)
    }

    func testS38_aFilesOwnNameGivesAnExtensionAndNothingElseAndAReaderSendsNoFile() async throws {
        let (api, tok) = try setup(inbox: true)
        let address = "\(testHost)/work/0.0"
        // A name with a path in it: only its last word reaches the file's name, under the host's inbox.
        let stamped = Rx("^[0-9]{8}-[0-9]{6}-[a-z0-9]{6}\\.[a-z0-9]{1,8}$")
        let first = try await postFile(tok, address, filename: "../../etc/x.sh/", type: Files.octet, data: Data("not a script\n".utf8))
        XCTAssertEqual(201, first.status, first.body)
        let path = URL(fileURLWithPath: try Json.sent(first.body).path)
        XCTAssertEqual(core.inbox.path, path.deletingLastPathComponent().path, path.path)
        XCTAssertTrue(stamped.matches(path.lastPathComponent), path.path)
        XCTAssertTrue(inboxFiles().contains { $0.lastPathComponent == path.lastPathComponent })
        try await pause(2_100)
        // An extension that is no word gives .bin; one in capitals lands lowercased.
        let second = try await postFile(tok, address, filename: "x.a b", type: Files.octet, data: Data([1, 2, 3]))
        XCTAssertEqual(201, second.status, second.body)
        XCTAssertTrue(try Json.sent(second.body).path.hasSuffix(".bin"), second.body)
        try await pause(2_100)
        let third = try await postFile(tok, address, filename: "x.ABC", type: Files.octet, data: Data([1, 2, 3]))
        XCTAssertEqual(201, third.status, third.body)
        XCTAssertTrue(try Json.sent(third.body).path.hasSuffix(".abc"), third.body)
        // A reader is refused whatever the type; the client refuses an extension that is no word before any request.
        let reader = client(try core.token(write: nil))
        let refused = await code(try await reader.sendFile(address, data: Data([1]), type: Files.octet, ext: "pcap"))
        XCTAssertEqual("read_only", refused)
        let before = relay.seen.count
        await assertInvalid(try await api.sendFile(address, data: Data([1]), type: Files.octet, ext: "a/b"))
        await assertInvalid(try await api.sendFile(address, data: Data([1]), type: "text/html"))
        XCTAssertEqual(before, relay.seen.count)
        XCTAssertEqual(3, inboxFiles().count)
    }

    func testF39_aFileOfAnyTypeLandsUnderTheNamesExtensionAndComesBackAsItWent() async throws {
        let (api, _) = try setup(inbox: true)
        let address = "\(testHost)/work/0.0"
        let capture = Data([0xd4, 0xc3, 0xb2, 0xa1, 2, 0, 4, 0]) + Data((0..<40).map { UInt8(truncatingIfNeeded: $0 * 7) })
        let pcap = try await api.sendFile(address, data: capture, type: Files.type("application/vnd.tcpdump.pcap", name: "capture.pcap"),
                                          ext: Files.ext("capture.pcap"))
        XCTAssertTrue(pcap.path.hasSuffix(".pcap"), pcap.path)
        XCTAssertEqual(Int64(capture.count), pcap.bytes)
        try await pause(2_100)
        let source = Data("print('hi')\n".utf8)
        let py = try await api.sendFile(address, data: source, type: Files.type("text/x-python", name: "tool.py"), ext: Files.ext("tool.py"))
        XCTAssertTrue(py.path.hasSuffix(".py"), py.path)
        // Both paths are links in a pane's text, by the inbox pattern.
        let pcapName = URL(fileURLWithPath: pcap.path).lastPathComponent
        let pyName = URL(fileURLWithPath: py.path).lastPathComponent
        XCTAssertEqual([pcapName, pyName], Links.findFiles("see \(pcap.path) and \(py.path).").map { $0.name })
        // Read back: the bytes as they went; a kind the host does not show comes as a download or plain text, never sniffed.
        let back = try await api.readFile(address, name: pcapName)
        XCTAssertEqual(capture, back.bytes)
        XCTAssertEqual(Files.octet, back.type.before(";"))
        let backPy = try await api.readFile(address, name: pyName)
        XCTAssertEqual(source, backPy.bytes)
        XCTAssertTrue([Files.octet, "text/plain"].contains(backPy.type.before(";")), backPy.type)
        XCTAssertEqual(2, inboxFiles().count)
    }

    func testF40_theListingMarksTheOnlyPaneOfItsSessionAsLast() async throws {
        let (api, _) = try setup(allowClose: true)
        let last = try await api.panes().single().last
        XCTAssertTrue(last, "the session's only pane is its last")
        let made = try await api.split(testHost, session: "work", window: 0, direction: "v")
        try await waitFor("two panes") { try await api.panes().count == 2 }
        let both = try await api.panes()
        XCTAssertFalse(both.contains { $0.last }, "neither of two is the last")
        try await pause(2_100)
        try await api.closePane(made.address)
        try await waitFor("one pane again, the last") {
            let panes = try await api.panes()
            return panes.count == 1 && panes[0].last
        }
    }

    /// A repository under the root with two worktrees beside it and one outside, as the core's own test lays
    /// them out: `main` holds `docs/top.md` and `docs/both.md`, `feature` the plans and its own `both.md` and a
    /// secret, `fix` an older plan b, `outside` a file no root covers. The pane's shell starts in `main`.
    private func repoWithWorktrees() throws -> (base: URL, root: URL, main: URL) {
        let fm = FileManager.default
        let base = tempDir("mxw-wt-")
        cleanups.append { try? fm.removeItem(at: base) }
        let root = base.appendingPathComponent("work")
        let main = root.appendingPathComponent("main")
        try fm.createDirectory(at: main, withIntermediateDirectories: true)
        try writeFile(base, "work/main/README", "a repository\n")
        try git(main, "init", "-q", "-b", "main")
        try git(main, "add", ".")
        try git(main, "commit", "-q", "-m", "first")
        try git(main, "worktree", "add", "-q", "-b", "feature", root.appendingPathComponent("feature").path)
        try git(main, "worktree", "add", "-q", "-b", "fix", root.appendingPathComponent("fix").path)
        try git(main, "worktree", "add", "-q", "-b", "outside", base.appendingPathComponent("outside").path)
        try writeFile(base, "work/main/docs/top.md", "top of main\n")
        try writeFile(base, "work/main/docs/both.md", "both, main's copy\n")
        try fm.createDirectory(at: main.appendingPathComponent("web"), withIntermediateDirectories: true)
        try writeFile(base, "work/feature/docs/plans/a.md", "plan a, from feature\n")
        try writeFile(base, "work/feature/docs/plans/b.md", "plan b, from feature\n")
        try writeFile(base, "work/feature/docs/both.md", "both, feature's copy\n")
        try writeFile(base, "work/feature/key.pem", "not-a-key")
        try writeFile(base, "work/fix/docs/plans/b.md", "plan b, from fix\n")
        try writeFile(base, "outside/docs/out.md", "outside\n")
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: root.appendingPathComponent("feature/docs/plans/b.md").path)
        return (base, root, main)
    }

    /// A query value as a form writes it: letters, digits and `.-*_` as they are, a space as `+`, the rest as `%XX`.
    private func formEncoded(_ s: String) -> String {
        var out = ""
        for b in s.utf8 {
            let c = Character(Unicode.Scalar(b))
            if (b < 0x80 && (c.isLetter || c.isNumber)) || ".-*_".contains(c) {
                out.append(c)
            } else if b == 0x20 {
                out.append("+")
            } else {
                out += "%" + (b < 16 ? "0" : "") + String(b, radix: 16, uppercase: true)
            }
        }
        return out
    }

    /// A preview asked raw: the status and the `Muxway-File` header, so a refusal is seen to carry none.
    private func rawPreview(_ tok: String, _ address: String, _ path: String) async throws -> (status: Int, found: String?) {
        let a = try await Http.call("GET", "\(core.url)/v1/panes/\(address)/preview?path=\(formEncoded(path))", headers: ["Authorization": "Bearer \(tok)"])
        return (a.status, a.header("Muxway-File"))
    }

    private func sameFile(_ expected: URL, _ found: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(canonical(expected.path), canonical(found), file: file, line: line)
    }

    func testS41_theFoundFileIsNamedToAWriterAloneAndNeverFromOutsideTheRoots() async throws {
        let (_, root, main) = try repoWithWorktrees()
        let (api, tok) = try setup(preview: root)
        let address = "\(testHost)/work/0.0"
        try core.cdTo("work:0.0", main)
        // A reader is refused before any lookup; so is a writer of a read-only pane.
        let reader = client(try core.token(write: nil))
        var refused = await code(try await reader.previewFile(address, path: "docs/plans/a.md"))
        XCTAssertEqual("read_only", refused)
        core.tmux("split-window", "-t", "work:0", "-v", "-c", main.path)
        try core.cli("expose", "--tmux-name", core.tmux, "-t", "work:0.1")
        try await waitFor("two panes listed") { try await api.panes().count == 2 }
        refused = await code(try await api.previewFile("\(testHost)/work/0.1", path: "docs/plans/a.md"))
        XCTAssertEqual("read_only", refused)
        // One refusal for a worktree outside the roots, a secret only a worktree has, git's own file and a file nowhere; none names a path.
        for path in ["docs/out.md", "key.pem", ".git/worktrees/feature/gitdir", "docs/plans/c.md"] {
            try await pause(520)
            refused = await code(try await api.previewFile(address, path: path))
            XCTAssertEqual("not_found", refused, path)
            try await pause(520)
            let r = try await rawPreview(tok, address, path)
            XCTAssertEqual(404, r.status, path)
            XCTAssertNil(r.found, path)
        }
        // The worktree's own file is still served to the writer, and the header is the path on the host.
        try await pause(520)
        let served = try await rawPreview(tok, address, "docs/plans/a.md")
        XCTAssertEqual(200, served.status)
        sameFile(root.appendingPathComponent("feature/docs/plans/a.md"), try XCTUnwrap(served.found))
        // The logs name the file, never its content.
        let logs = Env.logs(method)
        for f in ["hub.log", "agent.log"] {
            let text = FileManager.default.contents(atPath: logs.appendingPathComponent(f).path).map { String(decoding: $0, as: UTF8.self) } ?? ""
            XCTAssertFalse(text.contains("plan a, from") || text.contains("not-a-key"), f)
        }
    }

    func testF41_aRelativePathFindsItsFileUpTheTreeOrInAnotherWorktreeAndSaysWhere() async throws {
        let (_, root, main) = try repoWithWorktrees()
        let (api, _) = try setup(preview: root)
        let address = "\(testHost)/work/0.0"
        try core.cdTo("work:0.0", main)
        // Only a worktree has it: its bytes, and where.
        let a = try await api.previewFile(address, path: "docs/plans/a.md")
        XCTAssertEqual("text/plain", a.type)
        XCTAssertEqual("plan a, from feature\n", String(decoding: a.bytes, as: UTF8.self))
        sameFile(root.appendingPathComponent("feature/docs/plans/a.md"), a.found)
        // The pane's own copy wins over a worktree's, and says nothing.
        try await pause(520)
        let both = try await api.previewFile(address, path: "docs/both.md")
        XCTAssertEqual("both, main's copy\n", String(decoding: both.bytes, as: UTF8.self))
        XCTAssertEqual("", both.found)
        // Two worktrees have it: the newest copy.
        try await pause(520)
        let b = try await api.previewFile(address, path: "docs/plans/b.md")
        XCTAssertEqual("plan b, from fix\n", String(decoding: b.bytes, as: UTF8.self))
        sameFile(root.appendingPathComponent("fix/docs/plans/b.md"), b.found)
        // From a subdirectory, up the tree to the repository's top.
        try core.cdTo("work:0.0", main.appendingPathComponent("web"))
        try await pause(520)
        let top = try await api.previewFile(address, path: "docs/top.md")
        XCTAssertEqual("top of main\n", String(decoding: top.bytes, as: UTF8.self))
        sameFile(main.appendingPathComponent("docs/top.md"), top.found)
    }

    func testF42_aTileKnowsItsPaneByIdAndFollowsItWhenTheHostRenumbers() async throws {
        let (api, _) = try setup()
        try await api.split(testHost, session: "work", window: 0, direction: "h")
        try await waitFor("two panes") { try await api.panes().count == 2 }
        let before = try await api.panes().sorted { $0.paneIndex < $1.paneIndex }
        guard before.count == 2 else { return XCTFail("two panes, not \(before.count)") }
        let first = before[0]
        let second = before[1]
        XCTAssertTrue(Follow.id.matches(first.paneId), first.paneId)
        XCTAssertNotEqual(first.paneId, second.paneId)
        // A read names the pane it answers for: each tile's own, and no other's.
        let readFirst = try await read(api, first.address, 50)
        XCTAssertEqual(first.paneId, readFirst.pane.paneId)
        let readSecond = try await read(api, second.address, 50)
        XCTAssertEqual(second.paneId, readSecond.pane.paneId)
        XCTAssertTrue(Follow.own(first.paneId, read: first.paneId))
        XCTAssertFalse(Follow.own(first.paneId, read: second.paneId))
        // The first pane exits on the host: tmux renumbers the second to the first's address.
        core.tmux("kill-pane", "-t", "work:0.0")
        try await waitFor("one pane listed") { try await api.panes().count == 1 }
        let now = try await api.panes().single()
        XCTAssertEqual(first.address, now.address)
        XCTAssertEqual(second.paneId, now.paneId)
        // The read at the first's address is the second's: a stranger to the first tile, the second's own.
        let read = try await self.read(api, first.address, 50)
        XCTAssertFalse(Follow.own(first.paneId, read: read.pane.paneId))
        XCTAssertTrue(Follow.own(second.paneId, read: read.pane.paneId))
        let gone = await code(try await api.read(second.address, lines: 50, etag: nil))
        XCTAssertEqual("not_found", gone)
        // The listing moves the second tile to the first's address and drops the first, in one pass.
        let ids = [first.key: first.paneId, second.key: second.paneId]
        let panes = try await api.panes()
        let hosts = try await api.hosts()
        let out = Follow.reconcile("", open: [first.key, second.key], idOf: { ids[$0] ?? "" }, missing: [], panes: panes,
                                   hostOnline: { h in hosts.contains { $0.name == h && $0.online } })
        XCTAssertEqual([first.key], out.gone)
        XCTAssertEqual([second.key: first.key], out.moved)
    }

    private var deskTwo: Desk {
        Desk(panes: ["\(testHost)/work/0.0", "\(testHost)/work/0.1"], focused: "\(testHost)/work/0.1", arrangement: "custom",
             tree: .split(horizontal: true, children: [.leaf(index: 0), .leaf(index: 1)], key: "r"), weights: ["r": [0.6, 0.4]])
    }

    func testS43_theDeskNeedsAWriteGrantAndNamesOnlyWhatTheWriterReads() async throws {
        let (api, tok) = try setup()
        try await api.split(testHost, session: "work", window: 0, direction: "h")
        try await waitFor("two panes") { try await api.panes().count == 2 }
        let a = "\(testHost)/work/0.0"
        let h = testHost
        let reader = client(try core.token(write: nil))
        let narrow = client(try core.token(read: a, write: a))
        // Nothing yet: an empty desk, readable by a reader, with a tag.
        let got = try await reader.desk(nil)
        let (empty, etag) = try XCTUnwrap(got)
        XCTAssertEqual("panes", empty.view)
        XCTAssertTrue(empty.panes.isEmpty)
        XCTAssertFalse(etag.isEmpty)
        XCTAssertFalse(Desks.holds(empty))
        // A read-only token writes nothing; a token with one pane's grants names no other pane.
        var refused = await code(try await reader.putDesk(deskTwo))
        XCTAssertEqual("read_only", refused)
        refused = await code(try await narrow.putDesk(deskTwo))
        XCTAssertEqual("not_yours", refused)
        // Odd bodies the client would not build: the hub refuses each.
        for body in [
            // More panes than a desk takes (the hub's cap is eight).
            #"{"view":"panes","panes":["\#(a)","\#(h)/work/0.1","\#(h)/work/0.2","\#(h)/work/0.3","\#(h)/work/0.4","\#(h)/work/0.5","\#(h)/work/0.6","\#(h)/work/0.7","\#(h)/work/0.8"]}"#,
            #"{"view":"panes","panes":["\#(a)","\#(a)"]}"#,
            #"{"view":"panes","panes":["alice laptop/work/0.0"]}"#,
            #"{"view":"board","panes":["\#(a)"]}"#,
            #"{"view":"panes","panes":["\#(a)","\#(h)/work/0.1"],"tree":{"kind":"h","key":"r","children":[0]}}"#,
            #"{"view":"panes","panes":["\#(a)"],"weights":{"r":[2,0.5]}}"#,
            "nope",
        ] {
            let status = try await raw(tok, "PUT", "/v1/desk", body)
            XCTAssertEqual(400, status, body)
        }
        // Nothing of that landed.
        let still = try await api.desk(nil)
        XCTAssertTrue(try XCTUnwrap(still).desk.panes.isEmpty)
        // The full token's desk, read by the narrow one: the other pane left out, the tree and the focus with it.
        try await api.putDesk(deskTwo)
        let narrowed = try await narrow.desk(nil)
        let seen = try XCTUnwrap(narrowed).desk
        XCTAssertEqual([a], seen.panes)
        XCTAssertNil(seen.tree)
        XCTAssertEqual("", seen.arrangement)
        XCTAssertEqual("", seen.focused)
        XCTAssertTrue(Desks.holds(seen))
    }

    func testF43_theDeskIsSharedTellsEveryClientAndCountsItsWrites() async throws {
        let (api, _) = try setup()
        try await api.split(testHost, session: "work", window: 0, direction: "h")
        try await waitFor("two panes") { try await api.panes().count == 2 }
        let other = client(try core.token())
        let cursor = try await other.events(nil, wait: 0).next
        let stored = try await api.putDesk(deskTwo)
        XCTAssertEqual("phone", stored.by)
        XCTAssertTrue(stored.rev >= 1)
        XCTAssertTrue(stored.updated > 0)
        XCTAssertTrue(Desks.same(stored, b: deskTwo))
        XCTAssertEqual("desk · 2 panes · custom · by phone", Desks.words(stored))
        // Read back by another client, with the tag; the desk event reached its long poll, naming no pane.
        let got = try await other.desk(nil)
        let (read, etag) = try XCTUnwrap(got)
        XCTAssertTrue(Desks.same(read, b: stored))
        XCTAssertEqual(stored.rev, read.rev)
        let same = try await other.desk(etag)
        XCTAssertNil(same)
        let ev = try await other.events(cursor, wait: 2).events.must { $0.kind == "desk" }
        XCTAssertEqual("", ev.address)
        XCTAssertEqual(String(stored.rev), ev.text)
        // A second write counts up; a window desk round-trips.
        let w = try await api.putDesk(Desk(view: "window", focused: "\(testHost)/work/0.0", window: "\(testHost)/work/0"))
        XCTAssertTrue(w.rev > stored.rev)
        let reread = try await other.desk(nil)
        let again = try XCTUnwrap(reread).desk
        XCTAssertEqual("window", again.view)
        XCTAssertEqual("\(testHost)/work/0", again.window)
        XCTAssertEqual("\(testHost)/work/0.0", again.focused)
        XCTAssertEqual("desk · the window \(testHost)/work/0", Desks.words(again))
    }

    /// A raw GET with the bearer token (none when empty), as any client would send it; the status.
    private func status(_ tok: String, _ path: String) async throws -> Int {
        try await Http.call("GET", "\(core.url)\(path)", headers: tok.isEmpty ? [:] : ["Authorization": "Bearer \(tok)"]).status
    }

    func testS44_theColourMapIsAWritersAndAReaderIsRefused() async throws {
        let (api, tok) = try setup()
        if try await status(tok, "/v1/colours") == 404 { throw XCTSkip("hub without the colour map") }
        // The map holds the owner's directories: a reader is refused, as is a request with no token.
        let readerTok = try core.token(write: nil)
        let reader = client(readerTok)
        var refused = await code(try await reader.colours(nil))
        XCTAssertEqual("read_only", refused)
        var answered = try await status("", "/v1/colours")
        XCTAssertEqual(401, answered)
        answered = try await status("mxt_" + String(repeating: "A", count: 43), "/v1/colours")
        XCTAssertEqual(401, answered)
        // Nothing written yet: an empty map at revision 0, and its tag answers unchanged.
        let first = try await api.colours(nil)
        let (empty, etag) = try XCTUnwrap(first)
        XCTAssertEqual(ColourMap(), empty)
        let same = try await api.colours(etag)
        XCTAssertNil(same)
        // Pins written by another client are read back, a pin of none among them.
        let pins = #"{"/home/alice/src/app":"mint","/home/alice/tmp":"none"}"#
        answered = try await raw(tok, "PUT", "/v1/colours", #"{"colours":\#(pins),"rev":\#(empty.rev)}"#)
        XCTAssertEqual(200, answered)
        let second = try await api.colours(etag)
        let (read, etag2) = try XCTUnwrap(second)
        XCTAssertEqual(["/home/alice/src/app": "mint", "/home/alice/tmp": "none"], read.colours)
        XCTAssertEqual(empty.rev + 1, read.rev)
        XCTAssertEqual("mint", Colours.of("/home/alice/src/app", pins: read.colours))
        XCTAssertNil(Colours.of("/home/alice/tmp", pins: read.colours))
        // A name outside the table, a relative path, a path that climbs: the hub keeps none of
        // them, a reader writes nothing, and the map is as it was.
        for bad in [#"{"/home/alice/src/app":"crimson"}"#, #"{"src/app":"gold"}"#, #"{"/home/alice/../bob":"gold"}"#] {
            answered = try await raw(tok, "PUT", "/v1/colours", #"{"colours":\#(bad),"rev":\#(read.rev)}"#)
            XCTAssertEqual(400, answered, bad)
        }
        answered = try await raw(readerTok, "PUT", "/v1/colours", #"{"colours":{},"rev":\#(read.rev)}"#)
        XCTAssertEqual(403, answered)
        let unchanged = try await api.colours(etag2)
        XCTAssertNil(unchanged)
        // The listing tells a reader no directory, so there is nothing of the map it could use.
        let cwd = try await reader.panes().single().cwd
        XCTAssertNil(cwd)
    }

    func testS45_briefGoesWithATextOnlyToAHostThatListsItAndAddsNothingToWhatIsTyped() async throws {
        let (api, tok) = try setup()
        let address = "\(testHost)/work/0.0"
        if try await !api.hosts().single({ $0.name == testHost }).brief { throw XCTSkip("host without brief answers") }
        // The text is typed exactly as without the flag.
        try await api.type(address, text: "echo brief-ok", brief: true)
        try await waitPane("$ echo brief-ok")
        XCTAssertFalse(core.pane().contains("brief\":"))
        XCTAssertEqual(1, Rx("brief").findAll(core.pane()).count)
        // It is a boolean, and goes with a text alone: with a key or the mouse nothing is typed.
        for bad in [
            #"{"text":"x","brief":"yes"}"#, #"{"key":"Enter","brief":true}"#, #"{"key":"Enter","brief":false}"#,
            #"{"mouse":{"button":"left","x":1,"y":1},"brief":true}"#,
        ] {
            let status = try await post(tok, address, bad)
            XCTAssertEqual(400, status, bad)
        }
        // It needs the write grant and nothing beyond it: a reader's text is refused with or without.
        let readerTok = try core.token(write: nil)
        let status = try await post(readerTok, address, #"{"text":"x","brief":true}"#)
        XCTAssertEqual(403, status)
        try await pause(300)
        XCTAssertEqual("$ echo brief-ok", core.pane().trimmed)
    }

    func testF44_aPinChangesThePanesColourAndTheEventSaysSo() async throws {
        let (root, repo) = try repoUnderRoot()
        let (api, tok) = try setup(preview: root)
        if try await status(tok, "/v1/colours") == 404 { throw XCTSkip("hub without the colour map") }
        try core.cdTo("work:0.0", repo)
        try await waitFor("cwd listed") { try await api.panes().single().cwd != nil }
        let listed = try await api.panes().single().cwd
        let cwd = try XCTUnwrap(listed)
        // No pin: the colour is the formula's, worked out from the path alone.
        let first = try await api.colours(nil)
        let (map, etag) = try XCTUnwrap(first)
        let formula = Colours.ofPath(cwd)
        XCTAssertEqual(formula, Colours.of(cwd, pins: map.colours))
        // Another client pins another colour on that exact directory: an event says the map
        // changed, naming no pane, and the pane takes the pin.
        let other = try Colours.names.must { $0 != formula }
        let cursor = try await api.events(nil, wait: 0).next
        func pin(_ colour: String, rev: Int64) -> String {
            WireValue.write([("colours", .object([cwd: .string(colour)])), ("rev", .int(rev))])
        }
        var answered = try await raw(tok, "PUT", "/v1/colours", pin(other, rev: map.rev))
        XCTAssertEqual(200, answered)
        let ev = try await api.events(cursor, wait: 5).events.must { $0.kind == "colours" }
        XCTAssertEqual("", ev.address)
        let second = try await api.colours(etag)
        let (pinned, etag2) = try XCTUnwrap(second)
        XCTAssertEqual(ev.text, String(pinned.rev))
        XCTAssertEqual(other, Colours.of(cwd, pins: pinned.colours))
        // none takes the colour away; a write at a revision that moved is refused, and nothing changes.
        answered = try await raw(tok, "PUT", "/v1/colours", #"{"colours":{},"rev":\#(map.rev)}"#)
        XCTAssertEqual(409, answered)
        answered = try await raw(tok, "PUT", "/v1/colours", pin("none", rev: pinned.rev))
        XCTAssertEqual(200, answered)
        let third = try await api.colours(etag2)
        let none = try XCTUnwrap(third).map
        XCTAssertNil(Colours.of(cwd, pins: none.colours))
        // The event is a revision and nothing else: no path and no colour travels with it, and a
        // reader, who may hear it, is still refused the map.
        for e in try await api.events(cursor, wait: 0).events where e.kind == "colours" {
            XCTAssertTrue(e.text.unicodeScalars.allSatisfy { $0.properties.generalCategory == .decimalNumber }, e.text)
        }
        let reader = client(try core.token(write: nil))
        let refused = await code(try await reader.colours(nil))
        XCTAssertEqual("read_only", refused)
    }

    func testF45_aResizeTheHostCannotGiveSaysHeld() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        // Four panes side by side cannot be 40 columns wide: the floor under them needs more.
        for _ in 0..<3 { core.tmux("split-window", "-h", "-t", "work:0.0") }
        core.tmux("select-layout", "-t", "work:0", "even-horizontal")
        let narrow = try await api.resize(address, cols: 40, rows: 30, window: true)
        if !narrow.held { throw XCTSkip("agent that never says held") }
        XCTAssertTrue(narrow.pane.width >= 20)
        // The word settles it for the tile; a size that was given carries none.
        try await pause(1_100)
        let wide = try await api.resize(address, cols: 200, rows: 30, window: true)
        XCTAssertFalse(wide.held)
        try await api.release(address)
    }

    func testF46_aTurnThatEndedIsListedDoneUntilTheHarnessWorksAgain() async throws {
        let (api, _) = try setup()
        let address = "\(testHost)/work/0.0"
        let none = try await api.panes().single().doneAt
        XCTAssertEqual(0, none)
        let before = now()
        try core.notify("done", text: "the turn ended")
        try await waitFor("the notice listed") { try await api.panes().single().attention != nil }
        let waiting = try await api.panes().single()
        if waiting.doneAt <= 0 { throw XCTSkip("agent that never says done_at") }
        XCTAssertTrue(waiting.doneAt >= before - 5 && waiting.doneAt <= now() + 5)
        // While the notice stands the pane waits; done is what is left when it was looked at.
        func asClaude(_ p: Pane) -> Pane {
            var c = p
            c.command = "claude"
            return c
        }
        XCTAssertEqual(Lens.Status.waiting, Lens.status(asClaude(waiting), lastKind: nil, changed: false))
        try await api.key(address, name: "Down")
        try await waitFor("the notice cleared") { try await api.panes().single().attention == nil }
        let done = try await api.panes().single()
        XCTAssertEqual(waiting.doneAt, done.doneAt)
        XCTAssertEqual(Lens.Status.done, Lens.status(asClaude(done), lastKind: nil, changed: false))
        // A plain shell is no harness: its row stays quiet, and nothing of it is in the inbox.
        XCTAssertEqual(Lens.Status.quiet, Lens.status(done, lastKind: nil, changed: false))
        let inbox = try await api.inbox()
        XCTAssertTrue(inbox.isEmpty)
        // Set to work again, the mark goes.
        try core.notify("working", text: "")
        try await waitFor("the mark gone") { try await api.panes().single().doneAt == 0 }
    }

    // --- the run's own hygiene ---

    func testZ99_noSecretInAnyLogOfTheRun() async throws {
        let logs = Env.runDir.appendingPathComponent("logs")
        let secrets = Env.secrets.all.filter { $0.utf16.count > 12 }
        var found: [String] = []
        var files = 0
        let walk = FileManager.default.enumerator(at: logs, includingPropertiesForKeys: [.isRegularFileKey])
        while let f = walk?.nextObject() as? URL {
            guard (try? f.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                  let data = FileManager.default.contents(atPath: f.path) else { continue }
            files += 1
            let text = String(decoding: data, as: UTF8.self)
            for s in secrets where text.contains(s) {
                found.append("\(f.path.dropFirst(Env.runDir.path.count + 1)) (\(s.prefix(6))…)")
            }
        }
        // The run's check script writes secrets-check.txt, over every file of the run; this is the suite's own look at its logs.
        XCTAssertTrue(found.isEmpty, "secrets in logs: \(found) (\(secrets.count) secrets searched in \(files) logs)")
    }
}
