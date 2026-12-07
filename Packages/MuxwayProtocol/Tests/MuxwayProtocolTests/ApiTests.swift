import XCTest
@testable import MuxwayProtocol
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The client against a server that misbehaves on purpose.
final class ApiTests: XCTestCase {
    private let hub = FakeHub()
    private let token = "mxt_" + String(repeating: "A", count: 43)

    override func tearDown() {
        hub.close()
        super.tearDown()
    }

    private func api() -> Api { Api(baseUrl: hub.url, token: token, userAgent: "test") }

    private var seen: [Request] { hub.seen }

    private func object(_ r: Request) throws -> WireValue { try XCTUnwrap(WireValue.object(of: r.body)) }

    private func one(file: StaticString = #filePath, line: UInt = #line) throws -> Request {
        XCTAssertEqual(1, seen.count, file: file, line: line)
        return try XCTUnwrap(seen.first, file: file, line: line)
    }

    func testTokenGoesInTheBearerHeaderOnly() async throws {
        hub.answer = { _ in json(200, #"{"hosts":[]}"#) }
        _ = try await api().hosts()
        let r = try one()
        XCTAssertEqual("Bearer \(token)", r.header("Authorization"))
        XCTAssertFalse(r.uri.contains(token))
        XCTAssertEqual("/v1/hosts", r.path)
        XCTAssertEqual("application/json", r.header("Accept"))
    }

    /// Input carries this device's label, as a resize does, and only a label `Label.of` would
    /// give: a name of its own making never leaves the client, and nothing is sent.
    func testInputCarriesTheLabelAndRefusesOneLabelDoesNotGive() async throws {
        hub.answer = { _ in Response(204) }
        try await api().type("alice-laptop/work/0.0", text: "ls", client: "Pixel 9")
        try await api().key("alice-laptop/work/0.0", name: "Enter", client: "Pixel 9")
        try await api().mouse("alice-laptop/work/0.0", button: "left", x: 5, y: 3, client: "Pixel 9")
        for body in seen.map({ $0.text }) { XCTAssertTrue(body.contains("\"client\":\"Pixel 9\""), body) }
        for bad in ["  Pixel 9", "Pixel\u{07}9", String(repeating: "A", count: 40), ""] {
            await assertInvalid(try await api().type("alice-laptop/work/0.0", text: "ls", client: bad))
            await assertInvalid(try await api().key("alice-laptop/work/0.0", name: "Enter", client: bad))
            await assertInvalid(try await api().mouse("alice-laptop/work/0.0", button: "left", x: 5, y: 3, client: bad))
        }
        XCTAssertEqual(3, seen.count)
    }

    func testSplitAndNewSessionSendTheirBodiesAndTakeThePaneBack() async throws {
        hub.answer = { _ in json(201, #"{"pane":{"host":"alice-laptop","address":"alice-laptop/work/0.1","session":"work","window_index":0,"pane_index":1,"pane_id":"%5","mode":"write","title":"test-pane","command":"bash"}}"#) }
        let p = try await api().split("alice-laptop", session: "work", window: 0, direction: "h")
        XCTAssertEqual("alice-laptop/work/0.1", p.address)
        XCTAssertTrue(p.writable)
        try await api().newSession("alice-laptop", name: "scratch")
        XCTAssertEqual("/v1/windows/alice-laptop/work/0/panes", seen[0].path)
        XCTAssertEqual(#"{"direction":"h"}"#, seen[0].text)
        XCTAssertEqual("/v1/hosts/alice-laptop/sessions", seen[1].path)
        XCTAssertEqual(#"{"name":"scratch"}"#, seen[1].text)
        for bad in ["Scratch", "a b", "a;b", "../x", "", String(repeating: "a", count: 33), "=work"] {
            await assertInvalid(try await api().newSession("alice-laptop", name: bad))
        }
        await assertInvalid(try await api().split("alice-laptop", session: "work", window: 0, direction: "x"))
        XCTAssertEqual(2, seen.count)
    }

    func testTheDeskIsAskedWithTheTagWrittenWithoutTheHubsFieldsAndReadDefensively() async throws {
        let desk = #"{"view":"panes","panes":["alice-laptop/work/0.0","alice-laptop/work/0.1"],"focused":"alice-laptop/work/0.1","arrangement":"row","minimised":[],"updated":1767225600,"by":"web","rev":12}"#
        hub.answer = { r in
            r.header("If-None-Match") == "\"abc\"" ? Response(304)
                : Response(200, body: Data(#"{"desk":\#(desk)}"#.utf8), headers: ["Content-Type": "application/json", "ETag": "\"abc\""])
        }
        let got = try await api().desk(nil)
        let (d, etag) = try XCTUnwrap(got)
        XCTAssertEqual("/v1/desk", seen[0].path)
        XCTAssertEqual(12, d.rev)
        XCTAssertEqual("web", d.by)
        XCTAssertEqual("alice-laptop/work/0.1", d.focused)
        XCTAssertEqual("\"abc\"", etag)
        let same = try await api().desk(etag)
        XCTAssertNil(same)
        XCTAssertEqual("\"abc\"", seen[1].header("If-None-Match"))
        // A write sends the view without updated, by and rev, and takes the stored desk back.
        hub.answer = { _ in json(200, #"{"desk":\#(desk)}"#) }
        let mine = Desk(panes: ["alice-laptop/work/0.0", "alice-laptop/work/0.1"], focused: "alice-laptop/work/0.1", arrangement: "row",
                        updated: 5, by: "phone", rev: 99)
        let stored = try await api().putDesk(mine)
        XCTAssertEqual("PUT", seen[2].method)
        let sent = try object(seen[2])
        XCTAssertEqual(.string("panes"), sent["view"])
        XCTAssertEqual(2, sent.optArray("panes")?.count)
        XCTAssertNil(sent["rev"])
        XCTAssertNil(sent["by"])
        XCTAssertNil(sent["updated"])
        XCTAssertEqual(12, stored.rev)
        // A hostile answer: a fifth pane, an odd address, a wrong tree, a weight of two, a long key, a control character in by.
        hub.answer = { _ in json(200, #"{"desk":{"view":"panes","panes":["alice-laptop/work/0.0","alice laptop/x/0.0"],"arrangement":"custom","tree":{"kind":"h","key":"r","children":[0]},"weights":{"\#(String(repeating: "k", count: 40))":[2,0.5]},"by":"we\u0007b","rev":3}}"#) }
        let hostile = try await api().desk(nil)
        let odd = try XCTUnwrap(hostile).desk
        XCTAssertEqual(["alice-laptop/work/0.0"], odd.panes)
        XCTAssertEqual("", odd.arrangement)
        XCTAssertNil(odd.tree)
        XCTAssertTrue(odd.weights.isEmpty)
        XCTAssertEqual("web", odd.by)
        // A read-only token's write is refused with the code, and a hub older than desks says not found.
        hub.answer = { _ in json(403, #"{"error":"read_only"}"#) }
        let readOnly = await refusal(try await api().putDesk(mine))
        XCTAssertEqual("read_only", readOnly?.code)
        hub.answer = { _ in json(404, #"{"error":"not_found"}"#) }
        let older = await refusal(try await api().desk(nil))
        XCTAssertEqual("not_found", older?.code)
    }

    func testResizeSendsColsAndRowsAndReleaseSendsFitAuto() async throws {
        hub.answer = { _ in json(200, #"{"pane":{"address":"h/w/0.0","width":40,"height":12,"mode":"write"}}"#) }
        let p = try await api().resize("h/w/0.0", cols: 40, rows: 12).pane
        XCTAssertEqual(40, p.width)
        XCTAssertEqual(12, p.height)
        try await api().release("h/w/0.0")
        XCTAssertEqual(["/v1/panes/h/w/0.0/resize", "/v1/panes/h/w/0.0/resize"], seen.map { $0.path })
        let sent = try object(seen[0])
        XCTAssertEqual(.int(40), sent["cols"])
        XCTAssertEqual(.int(12), sent["rows"])
        XCTAssertEqual(#"{"cols":40,"rows":12}"#, seen[0].text)
        XCTAssertEqual(.string("auto"), try object(seen[1])["fit"])
        await assertInvalid(try await api().resize("h/w/0.0", cols: 10, rows: 12))
        await assertInvalid(try await api().resize("h/w/0.0", cols: 40, rows: 400))
    }

    func testAPaneAloneSizesItsWindowAndIsZoomedOverItsSiblings() async throws {
        hub.answer = { _ in json(200, #"{"pane":{"address":"h/w/0.0","width":40,"height":12,"mode":"write","zoomed":true}}"#) }
        try await api().resize("h/w/0.0", cols: 40, rows: 12, window: true, zoom: true)
        try await api().resize("h/w/0.0", cols: 40, rows: 12, window: true)
        let zoomed = try object(seen[0])
        XCTAssertEqual(.string("window"), zoomed["scope"])
        XCTAssertEqual(.bool(true), zoomed["zoom"])
        let plain = try object(seen[1])
        XCTAssertEqual(.string("window"), plain["scope"])
        XCTAssertNil(plain["zoom"])
        // The size is checked here, whatever the scope, so nothing silly leaves the phone.
        await assertInvalid(try await api().resize("h/w/0.0", cols: 2, rows: 12, window: true, zoom: true))
    }

    func testALayoutGoesWithTheWindowScopeOnlyAndTheAnswersPanesAreRead() async throws {
        hub.answer = { _ in json(200, #"{"pane":{"address":"h/w/0.1","pane_id":"%3","width":60,"height":20,"mode":"write"},"panes":[{"address":"h/w/0.0","pane_id":"%4"},{"address":"h/w/0.1","pane_id":"%3"}]}"#) }
        let layout = "1d6c,121x39,0,0{60x39,0,0,3,60x39,0,0,4}"
        let r = try await api().resize("h/w/0.0", cols: 121, rows: 39, window: true, layout: layout)
        XCTAssertEqual("h/w/0.1", r.pane.address)
        XCTAssertEqual(["%4", "%3"], r.panes.map { $0.paneId })
        let sent = try object(try one())
        XCTAssertEqual(.string("window"), sent["scope"])
        XCTAssertEqual(.string(layout), sent["layout"])
        XCTAssertNil(sent["zoom"])
        // A layout without the window scope, over the hub's cap, or not a layout at all never leaves the phone.
        await assertInvalid(try await api().resize("h/w/0.0", cols: 121, rows: 39, layout: layout))
        await assertInvalid(try await api().resize("h/w/0.0", cols: 121, rows: 39, window: true, layout: "0000," + String(repeating: "1x1,0,0,1,", count: 300)))
        await assertInvalid(try await api().resize("h/w/0.0", cols: 121, rows: 39, window: true, layout: "1d6c,121x39,0,0,3;kill-server"))
        XCTAssertEqual(1, seen.count)
    }

    func testTheRepositorysChangesAndADiffAreAskedForAndAnOddPathNeverLeaves() async throws {
        hub.answer = { r in
            r.path.hasSuffix("/git") ? json(200, #"{"root":"/home/alice/work/repo","branch":"main","entries":[{"path":"src/a.go","kind":"modified"}]}"#)
                : json(200, #"{"diff":"+a\n","binary":false,"cut":false}"#)
        }
        let c = try await api().git("h/w/0.0")
        XCTAssertEqual("repo", c.repo)
        XCTAssertEqual(["src/a.go"], c.entries.map { $0.path })
        let d = try await api().gitDiff("h/w/0.0", path: "with space/-rf")
        XCTAssertEqual("+a\n", d.diff)
        XCTAssertEqual(["/v1/panes/h/w/0.0/git", "/v1/panes/h/w/0.0/git/diff?path=with%20space%2F-rf"], seen.map { $0.uri })
        await assertInvalid(try await api().gitDiff("h/w/0.0", path: "a\u{0}b"))
        await assertInvalid(try await api().gitDiff("h/w/0.0", path: ""))
        XCTAssertEqual(2, seen.count)
    }

    func testMouseSendsButtonAndCellAndRefusesNonsenseLocally() async throws {
        hub.answer = { _ in Response(204) }
        try await api().mouse("h/w/0.0", button: "left", x: 39, y: 9)
        let sent = try XCTUnwrap(try object(try one())["mouse"])
        XCTAssertEqual(.string("left"), sent["button"])
        XCTAssertEqual(.int(39), sent["x"])
        XCTAssertEqual(.int(9), sent["y"])
        await assertInvalid(try await api().mouse("h/w/0.0", button: "laser", x: 1, y: 1))
        await assertInvalid(try await api().mouse("h/w/0.0", button: "left", x: 0, y: 1))
        await assertInvalid(try await api().mouse("h/w/0.0", button: "left", x: 1, y: 301))
        await assertInvalid(try await api().mouse("h/w/0.0", button: "left", x: 1, y: 1, count: 2))
        await assertInvalid(try await api().mouse("h/w/0.0", button: "wheelup", x: 1, y: 1, count: 0))
        await assertInvalid(try await api().mouse("h/w/0.0", button: "wheelup", x: 1, y: 1, count: 51))
        XCTAssertEqual(1, seen.count)
        try await api().mouse("h/w/0.0", button: "wheelup", x: 2, y: 2, count: 50)
        XCTAssertEqual(.int(50), try object(seen[1])["mouse"]?["count"])
    }

    func testErrorsBecomeCodesWithoutTheToken() async throws {
        hub.answer = { _ in json(401, #"{"error":"unauthorized"}"#) }
        let refused = await refusal(try await api().panes())
        let e = try XCTUnwrap(refused)
        XCTAssertEqual(401, e.status)
        XCTAssertEqual("unauthorized", e.code)
        XCTAssertEqual("Token refused", e.message)
        XCTAssertTrue(ApiError.messageFor(429, "locked_out").contains("Wait ten minutes"))
        XCTAssertTrue(ApiError.messageFor(429, "locked_out").contains("network"))
        XCTAssertFalse(String(describing: e).contains(token))
        XCTAssertFalse(String(reflecting: e).contains(token))
        XCTAssertFalse(e.localizedDescription.contains(token))
    }

    func testAHugeBodyIsCapped() async throws {
        let big = "{\"panes\":[]," + "\"x\":\"" + String(repeating: "y", count: 10 * 1024 * 1024) + "\"}"
        hub.answer = { _ in json(200, big) }
        let e = await refusal(try await api().panes())
        XCTAssertEqual("bad_answer", e?.code)
    }

    func testNotJsonIsABadAnswer() async throws {
        hub.answer = { _ in Response(200, body: Data("<html>oops</html>".utf8), headers: ["Content-Type": "text/html"]) }
        let e = await refusal(try await api().hosts())
        XCTAssertEqual("bad_answer", e?.code)
    }

    func testControlCharactersInContentAreRemoved() async throws {
        hub.answer = { _ in json(200, #"{"pane":{"address":"h/w/0.0","mode":"read"},"content":"ok \u001b[31mred\u0007\n"}"#) }
        let r = try await api().read("h/w/0.0", lines: 50, etag: nil)
        XCTAssertEqual("ok \u{1b}[31mred\n", r?.content)
    }

    func testNotModifiedIsNull() async throws {
        hub.answer = { _ in Response(304) }
        let r = try await api().read("h/w/0.0", lines: 50, etag: "\"etag\"")
        XCTAssertNil(r)
        XCTAssertEqual("\"etag\"", try one().header("If-None-Match"))
        XCTAssertEqual("lines=50&ansi=1", try one().query)
    }

    func testAnEtagTheHubCannotHaveMeantIsDropped() async throws {
        let pane = Data(#"{"pane":{"address":"h/w/0.0","mode":"read"},"content":"x"}"#.utf8)
        hub.answer = { _ in Response(200, body: pane, headers: ["Content-Type": "application/json", "ETag": "\"ok\""]) }
        let ok = try await api().read("h/w/0.0", lines: 50, etag: nil)
        XCTAssertEqual("\"ok\"", ok?.etag)
        hub.answer = { _ in Response(200, body: pane, headers: ["Content-Type": "application/json", "ETag": "\"caf\u{7f}\""]) }
        let odd = try await api().read("h/w/0.0", lines: 50, etag: nil)
        XCTAssertEqual("", odd?.etag)
        // The Kotlin test's tag, with a byte that is no UTF-8: this platform's Foundation may refuse
        // such an answer whole, which is no connection; where it reads it, the tag is dropped.
        hub.answer = { _ in Response(200, body: pane, headers: ["Content-Type": "application/json", "ETag": "\"caf\u{e9}\u{7f}\""]) }
        do {
            let latin = try await api().read("h/w/0.0", lines: 50, etag: nil)
            XCTAssertEqual("", latin?.etag)
        } catch {
            XCTAssertEqual("offline", (error as? ApiError)?.code)
        }
        // And as the rule itself, whatever carried the answer.
        struct Tagged: Transport {
            let tag: String
            func send(_ request: HTTPRequest) async throws -> HTTPResponse {
                HTTPResponse(status: 200, headers: ["etag": tag], body: Data(#"{"pane":{"address":"h/w/0.0","mode":"read"},"content":"x"}"#.utf8))
            }
        }
        for (tag, kept) in [("\"ok\"", "\"ok\""), ("\"caf\u{e9}\u{7f}\"", ""), ("\"caf\u{e9}\"", ""), ("a\nb", ""), (String(repeating: "e", count: 257), ""),
                            (String(repeating: "e", count: 256), String(repeating: "e", count: 256))] {
            let r = try await Api(baseUrl: "https://hub.example.com", token: token, userAgent: "test", transport: Tagged(tag: tag)).read("h/w/0.0", lines: 50, etag: nil)
            XCTAssertEqual(kept, r?.etag)
        }
        hub.answer = { _ in Response(200, body: pane, headers: ["Content-Type": "application/json", "ETag": "\"" + String(repeating: "e", count: 300) + "\""]) }
        let long = try await api().read("h/w/0.0", lines: 50, etag: nil)
        XCTAssertEqual("", long?.etag)
        // One that slipped through anyway is a bad answer, not a crash.
        let e = await refusal(try await api().read("h/w/0.0", lines: 50, etag: "\"a\nb\""))
        XCTAssertEqual("bad_answer", e?.code)
    }

    func testTypingWithLinesAsksForTheScreenAndTakesItOrReadsAsBeforeOnNoContent() async throws {
        hub.answer = { _ in
            Response(200, body: Data(#"{"pane":{"address":"a/w/0.0","pane_id":"%3","mode":"write","width":80,"height":24},"content":"$ e\u001b[31m!\u001b[0m","trimmed":2}"#.utf8),
                     headers: ["Content-Type": "application/json", "ETag": "\"abc\""])
        }
        let typed = try await api().type("a/w/0.0", text: "e", lines: 40)
        let f = try XCTUnwrap(typed)
        XCTAssertEqual("$ e\u{1b}[31m!\u{1b}[0m", f.content)
        XCTAssertEqual("\"abc\"", f.etag)
        XCTAssertEqual(2, f.trimmed)
        XCTAssertEqual("%3", f.pane.paneId)
        let r = try one()
        XCTAssertEqual("POST", r.method)
        XCTAssertEqual("/v1/panes/a/w/0.0/input", r.path)
        XCTAssertTrue(r.uri.hasSuffix("?read=1&lines=40&ansi=1"), r.uri)
        XCTAssertEqual(#"{"text":"e"}"#, r.text)
        // No screen from an older hub: nil, and the caller reads as before.
        hub.clear()
        hub.answer = { _ in Response(204) }
        let none = try await api().key("a/w/0.0", name: "Enter", lines: 40)
        XCTAssertNil(none)
        XCTAssertTrue(try one().uri.contains("read=1&lines=40"))
        // Without lines the input goes as it always did.
        hub.clear()
        let plain = try await api().key("a/w/0.0", name: "Enter")
        XCTAssertNil(plain)
        XCTAssertFalse(try one().uri.contains("read"))
        // Lines the hub would refuse never leave.
        hub.clear()
        await assertInvalid(try await api().type("a/w/0.0", text: "e", lines: Api.maxLines + 1))
        XCTAssertTrue(seen.isEmpty)
    }

    func testInputIsFilteredBeforeItLeaves() async throws {
        hub.answer = { _ in Response(204) }
        try await api().type("h/w/0.0", text: "echo\u{0} hi\r\n")
        XCTAssertEqual("/v1/panes/h/w/0.0/input", try one().path)
        XCTAssertEqual(#"{"text":"echo hi\n"}"#, try one().text)
        await assertInvalid(try await api().type("h/w/0.0", text: "\u{07}\u{1b}"))
        await assertInvalid(try await api().type("h/w/0.0", text: String(repeating: "x", count: 4097)))
        await assertInvalid(try await api().key("h/w/0.0", name: "C-;"))
        XCTAssertEqual(1, seen.count)
    }

    func testAnAnswerSendsTheChoiceAsGivenAndRefusesWhatTheHubWould() async throws {
        hub.answer = { _ in Response(204) }
        try await api().answer("h/w/0.0", choice: "yes")
        XCTAssertEqual("/v1/panes/h/w/0.0/answer", try one().path)
        XCTAssertEqual(#"{"choice":"yes"}"#, try one().text)
        for bad in ["", String(repeating: "x", count: 41), "a|b", "yes\u{07}"] { await assertInvalid(try await api().answer("h/w/0.0", choice: bad)) }
        XCTAssertEqual(1, seen.count)
        hub.answer = { _ in json(409, #"{"error":"no_question"}"#) }
        let e = await refusal(try await api().answer("h/w/0.0", choice: "yes"))
        XCTAssertEqual("no_question", e?.code)
        XCTAssertEqual("Nothing waits there any more", e?.message)
        hub.answer = { _ in json(200, #"{"inbox":[{"session":"work","window_index":0,"pane_index":0,"attention":{"kind":"done","at":1,"text":""}}],"count":1}"#) }
        let inbox = try await api().inbox()
        XCTAssertEqual(["done"], inbox.map { $0.attention?.kind })
        XCTAssertEqual("/v1/inbox", seen.last?.path)
    }

    func testAddressesArePercentEncoded() async throws {
        hub.answer = { _ in Response(204) }
        try await api().key("alice-laptop/@build", name: "Enter")
        try await api().key("alice-laptop/wo rk/1.0", name: "Enter")
        XCTAssertEqual("/v1/panes/alice-laptop/@build/input", seen[0].path)
        XCTAssertEqual("/v1/panes/alice-laptop/wo%20rk/1.0/input", seen[1].path)
    }

    // The dead server is a port held open but never listened on: every connection to it is
    // refused, and nothing else on the machine can take the port while the test runs, as it
    // could a closed server's.
    func testADeadServerIsOffline() async throws {
        hub.close()
        let held = HeldPort()
        // A request's own limit is 40 s, and Apple's URLSession does not give a refused loopback
        // connection up at once: it took 8 s on a Mac on a desk and the whole 40 s on a hosted
        // runner (0.007 s on Linux). The answer is the same whichever ends the wait, so this
        // request is given 3 s.
        let e = await refusal(try await Api(baseUrl: "http://127.0.0.1:\(held.port)", token: token, userAgent: "test",
                                            transport: Hurried(seconds: 3)).hosts())
        XCTAssertEqual("offline", e?.code)
        XCTAssertEqual("No connection", e?.message)
        withExtendedLifetime(held) {}
    }

    func testRedirectsAreNotFollowed() async throws {
        hub.answer = { _ in Response(302, headers: ["Location": "http://192.0.2.10/"]) }
        let e = await refusal(try await api().hosts())
        XCTAssertEqual(302, e?.status)
        XCTAssertEqual(1, seen.count)
    }

    func testEventsPassTheCursorAndWait() async throws {
        hub.answer = { _ in json(200, #"{"events":[],"next":7}"#) }
        let e = try await api().events(5, wait: 30)
        XCTAssertEqual(7, e.next)
        XCTAssertEqual("wait=30&limit=50&after=5", try one().query)
        XCTAssertTrue(try one().path.hasSuffix("/v1/events"))
    }

    func testAFileGoesAsOneMultipartPartAndThePathComesBackClean() async throws {
        hub.answer = { _ in json(201, #"{"path":"/home/alice/.config/muxway/agent/inbox/20261025-102235-56fwge.png\u0007\u001b[31m","bytes":10}"#) }
        let data = Data([0x89] + Array("PNG\r\n".utf8) + [UInt8](repeating: 0, count: 5))
        let sent = try await api().sendFile("alice-laptop/work/0.0", data: data, type: "image/png")
        XCTAssertEqual("/home/alice/.config/muxway/agent/inbox/20261025-102235-56fwge.png", sent.path)
        XCTAssertEqual(10, sent.bytes)
        let r = try one()
        XCTAssertEqual("POST", r.method)
        XCTAssertEqual("/v1/panes/alice-laptop/work/0.0/files", r.path)
        XCTAssertEqual("Bearer \(token)", r.header("Authorization"))
        let type = try XCTUnwrap(r.header("Content-Type"))
        XCTAssertTrue(type.hasPrefix("multipart/form-data; boundary="), type)
        let boundary = String(type.dropFirst("multipart/form-data; boundary=".count))
        let head = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"file\"\r\nContent-Type: image/png\r\n\r\n".utf8)
        let tail = Data("\r\n--\(boundary)--\r\n".utf8)
        XCTAssertEqual(head + data + tail, r.body)
        // Refused here, before any request: a type off the list, a file over the cap.
        await assertInvalid(try await api().sendFile("h/w/0.0", data: data, type: "image/svg+xml"))
        await assertInvalid(try await api().sendFile("h/w/0.0", data: Data(count: Files.maxBytes + 1), type: "text/plain"))
        XCTAssertEqual(1, seen.count)
        // An answer without a usable path is a bad answer, not a line to type.
        hub.answer = { _ in json(201, #"{"bytes":10}"#) }
        let none = await refusal(try await api().sendFile("h/w/0.0", data: data, type: "image/png"))
        XCTAssertEqual("bad_answer", none?.code)
        hub.answer = { _ in json(201, #"{"path":"\u0000\u0001"}"#) }
        let empty = await refusal(try await api().sendFile("h/w/0.0", data: data, type: "image/png"))
        XCTAssertEqual("bad_answer", empty?.code)
        hub.answer = { _ in json(415, #"{"error":"unsupported"}"#) }
        let e = await refusal(try await api().sendFile("h/w/0.0", data: data, type: "image/png"))
        XCTAssertEqual("unsupported", e?.code)
        XCTAssertEqual("Not a type the host takes", e?.message)
    }

    func testAPreviewSaysWhereTheHostFoundTheFileAndAnOddHeaderIsDropped() async throws {
        let text = Data("plan a, from feature\n".utf8)
        func headers(_ found: String?) -> [String: String] {
            var h = ["Content-Type": "text/plain; charset=utf-8"]
            if let found { h["Muxway-File"] = found }
            return h
        }
        hub.answer = { _ in Response(200, body: text, headers: headers("/home/alice/src/feature/docs/plans/a.md")) }
        let got = try await api().previewFile("alice-laptop/work/0.0", path: "docs/plans/a.md")
        XCTAssertEqual("/v1/panes/alice-laptop/work/0.0/preview?path=docs%2Fplans%2Fa.md", try one().uri)
        XCTAssertEqual("Bearer \(token)", try one().header("Authorization"))
        XCTAssertEqual("text/plain", got.type)
        XCTAssertEqual(text, got.bytes)
        XCTAssertEqual("/home/alice/src/feature/docs/plans/a.md", got.found)
        // The pane's own file carries no header; the inbox never does.
        hub.answer = { _ in Response(200, body: text, headers: headers(nil)) }
        let own = try await api().previewFile("alice-laptop/work/0.0", path: "docs/top.md")
        XCTAssertEqual("", own.found)
        let inbox = try await api().readFile("alice-laptop/work/0.0", name: "20261025-102235-56fwge.txt")
        XCTAssertEqual("", inbox.found)
        // A header the hub cannot have meant is shown as nothing: control characters and escapes go, a huge one is dropped whole.
        hub.answer = { _ in Response(200, body: text, headers: headers("/home/alice/a\u{07}\u{1b}[31m.md")) }
        let odd = try await api().previewFile("h/w/0.0", path: "a.md")
        XCTAssertEqual("/home/alice/a.md", odd.found)
        hub.answer = { _ in Response(200, body: text, headers: headers("/" + String(repeating: "a", count: 1024))) }
        let huge = try await api().previewFile("h/w/0.0", path: "a.md")
        XCTAssertEqual("", huge.found)
        hub.answer = { _ in Response(200, body: text, headers: headers("/" + String(repeating: "a", count: 1023))) }
        let most = try await api().previewFile("h/w/0.0", path: "a.md")
        XCTAssertEqual(1024, most.found.utf16.count)
        // A refusal is its code, and never a path.
        hub.answer = { _ in json(404, #"{"error":"not_found"}"#) }
        let e = await refusal(try await api().previewFile("h/w/0.0", path: "docs/out.md"))
        XCTAssertEqual("not_found", e?.code)
    }

    func testTheFilesProbeIsTrueOnlyOn204() async throws {
        hub.answer = { _ in Response(204) }
        let yes = try await api().takesFiles("alice-laptop/work/0.0")
        XCTAssertTrue(yes)
        XCTAssertEqual("/v1/panes/alice-laptop/work/0.0/files", try one().path)
        XCTAssertEqual("GET", try one().method)
        for answer in [json(404, #"{"error":"not_found"}"#), json(403, #"{"error":"read_only"}"#), json(200, "{}")] {
            hub.answer = { _ in answer }
            let no = try await api().takesFiles("h/w/0.0")
            XCTAssertFalse(no, "\(answer.status)")
        }
        // No connection is not a no: the probe is asked again later.
        let dead = Api(baseUrl: "http://127.0.0.1:1", token: token, userAgent: "test")
        let e = await refusal(try await dead.takesFiles("h/w/0.0"))
        XCTAssertEqual("offline", e?.code)
    }

    func testTranscriberProbeReadsTheStatus() async throws {
        hub.answer = { _ in Response(204) }
        let yes = try await api().hasTranscriber()
        XCTAssertTrue(yes)
        hub.answer = { _ in json(404, #"{"error":"not_found"}"#) }
        let no = try await api().hasTranscriber()
        XCTAssertFalse(no)
        hub.answer = { _ in json(401, #"{"error":"unauthorized"}"#) }
        _ = await refusal(try await api().hasTranscriber())
        XCTAssertEqual(["/v1/transcribe", "/v1/transcribe", "/v1/transcribe"], seen.map { $0.path })
        XCTAssertTrue(seen.allSatisfy { $0.method == "GET" })
    }

    func testTranscribeSendsTheWavAndReadsTheText() async throws {
        hub.answer = { _ in json(200, #"{"text":"run the\u0007 tests again"}"#) }
        let wav = Clip.wav(Data(count: 16000))
        let heard = try await api().transcribe(wav)
        XCTAssertEqual("run the tests again", heard)
        let r = try one()
        XCTAssertEqual("POST", r.method)
        XCTAssertEqual("/v1/transcribe", r.path)
        XCTAssertEqual("audio/wav", r.header("Content-Type"))
        XCTAssertEqual("Bearer \(token)", r.header("Authorization"))
        XCTAssertEqual(wav, r.body)
        hub.answer = { _ in json(502, #"{"error":"provider_unavailable"}"#) }
        let e = await refusal(try await api().transcribe(wav))
        XCTAssertEqual("Transcriber unavailable", e?.message)
        await assertInvalid(try await api().transcribe(Data(count: 10)))
        await assertInvalid(try await api().transcribe(Data(count: 5 << 20)))
    }

    func testMailPostsTheTextAloneAndTheMailboxAndTheFeedAreRead() async throws {
        hub.answer = { r in
            if r.method == "POST" { return json(201, #"{"mail":{"id":7,"at":1767225600}}"#) }
            if r.path == "/v1/talk" { return json(200, #"{"talk":[],"next":0}"#) }
            return json(200, #"{"mail":[{"id":7,"at":1,"actor":{"name":"phone"},"from":null,"text":"hi"}]}"#)
        }
        let id = try await api().mail("alice-laptop/@review", text: "run the tests\u{07} now")
        XCTAssertEqual(7, id)
        XCTAssertEqual("/v1/panes/alice-laptop/@review/mail", seen[0].path)
        XCTAssertEqual(#"{"text":"run the tests now"}"#, seen[0].text)
        let box = try await api().mailbox("alice-laptop/work/0.0")
        XCTAssertEqual(1, box.count)
        XCTAssertEqual("/v1/panes/alice-laptop/work/0.0/mail", seen[1].path)
        let talk = try await api().talk()
        XCTAssertTrue(talk.isEmpty)
        XCTAssertEqual("/v1/talk", seen[2].path)
        XCTAssertEqual("limit=100", seen[2].query)
        for bad in ["", "\u{07}", String(repeating: "x", count: 4001)] { await assertInvalid(try await api().mail("alice-laptop/work/0.0", text: bad)) }
        XCTAssertEqual(3, seen.count)
    }

    func testAShareIsMadeListedAndRevokedWithTheHubsChecksRepeatedHere() async throws {
        hub.answer = { r in
            if r.method == "POST" {
                return json(201, #"{"share":{"id":"3nK_abc","url":"https://hub.example.com/s/3nK_abc","password":"aaaa-bbbb-2222","expires":1767225600,"host":"alice-laptop","pane_id":"%3","address":"alice-laptop/work/0.0","watching":0}}"#)
            }
            return r.method == "DELETE" ? Response(204) : json(200, #"{"shares":[]}"#)
        }
        let s = try await api().share("alice-laptop/work/0.0", ttl: 3600, password: "aaaa-bbbb-2222")
        XCTAssertEqual("3nK_abc", s.id)
        XCTAssertEqual("aaaa-bbbb-2222", s.password)
        XCTAssertEqual("/v1/panes/alice-laptop/work/0.0/shares", seen[0].path)
        let sent = try object(seen[0])
        XCTAssertEqual(.int(3600), sent["ttl"])
        XCTAssertEqual(.string("aaaa-bbbb-2222"), sent["password"])
        let shares = try await api().shares()
        XCTAssertTrue(shares.isEmpty)
        XCTAssertEqual("/v1/shares", seen[1].path)
        try await api().revokeShare("3nK_abc")
        XCTAssertEqual("DELETE", seen[2].method)
        XCTAssertEqual("/v1/shares/3nK_abc", seen[2].path)
        for (ttl, pw) in [(59, "aaaa-bbbb-2222"), (604801, "aaaa-bbbb-2222"), (3600, "seven77"), (3600, "with\tab-in-it"), (3600, String(repeating: "x", count: 65))] {
            await assertInvalid(try await api().share("alice-laptop/work/0.0", ttl: ttl, password: pw))
        }
        for bad in ["", "../admin", "a b", String(repeating: "x", count: 65)] { await assertInvalid(try await api().revokeShare(bad)) }
        XCTAssertEqual(3, seen.count)
    }

    // The transport's own rules, which the Kotlin client gets from its platform's connection.

    /// A redirect is the answer it is: the address it names is never asked, so the token never reaches it.
    func testARedirectIsNeverFollowedAndItsTargetSeesNoRequestAndNoToken() async throws {
        let other = FakeHub()
        defer { other.close() }
        for status in [301, 302, 303, 307, 308] {
            hub.answer = { _ in Response(status, body: Data("moved".utf8), headers: ["Location": "\(other.url)/v1/hosts"]) }
            let e = await refusal(try await api().hosts())
            XCTAssertEqual(status, e?.status)
            // A write is not replayed elsewhere either.
            let w = await refusal(try await api().key("alice-laptop/work/0.0", name: "Enter"))
            XCTAssertEqual(status, w?.status)
        }
        XCTAssertEqual(10, seen.count)
        XCTAssertTrue(other.seen.isEmpty)
        XCTAssertFalse(other.seen.contains { $0.header("Authorization") != nil })
        // The transport hands the 3xx back as it came, its Location included.
        hub.answer = { _ in Response(302, headers: ["Location": "\(other.url)/x"]) }
        let url = try XCTUnwrap(URL(string: "\(hub.url)/v1/hosts"))
        let r = try await URLSessionTransport().send(HTTPRequest(method: "GET", url: url, headers: ["Authorization": "Bearer \(token)"], maxBody: 1024))
        XCTAssertEqual(302, r.status)
        XCTAssertEqual("\(other.url)/x", r.headers["location"])
        XCTAssertTrue(other.seen.isEmpty)
    }

    /// An answer over the cap is cut there and says so; a file over its cap is refused whole.
    func testAnOversizedBodyIsCutAtTheCapAndAFileOverItsCapIsRefused() async throws {
        let body = Data(repeating: 0x61, count: 300_000)
        hub.answer = { _ in Response(200, body: body, headers: ["Content-Type": "text/plain"]) }
        let url = try XCTUnwrap(URL(string: "\(hub.url)/v1/x"))
        let transport = URLSessionTransport()
        let cut = try await transport.send(HTTPRequest(method: "GET", url: url, maxBody: 1000))
        XCTAssertEqual(200, cut.status)
        XCTAssertTrue(cut.cut)
        XCTAssertEqual(body.prefix(1000), cut.body)
        let whole = try await transport.send(HTTPRequest(method: "GET", url: url, maxBody: 300_000))
        XCTAssertFalse(whole.cut)
        XCTAssertEqual(body, whole.body)
        let none = try await transport.send(HTTPRequest(method: "GET", url: url, maxBody: 0))
        XCTAssertTrue(none.cut)
        XCTAssertTrue(none.body.isEmpty)
        // A file of more than the eight megabytes a host serves is a bad answer, not a file.
        let big = Data(repeating: 0x62, count: 8 * 1024 * 1024 + 1)
        hub.answer = { _ in Response(200, body: big, headers: ["Content-Type": "text/plain"]) }
        let e = await refusal(try await api().readFile("alice-laptop/work/0.0", name: "big.txt"))
        XCTAssertEqual("bad_answer", e?.code)
        XCTAssertEqual(0, e?.status)
        let most = Data(repeating: 0x62, count: 8 * 1024 * 1024)
        hub.answer = { _ in Response(200, body: most, headers: ["Content-Type": "text/plain"]) }
        let fits = try await api().readFile("alice-laptop/work/0.0", name: "big.txt")
        XCTAssertEqual(most.count, fits.bytes.count)
        // An error's body over the cap is still its status, with no code read out of half a document.
        hub.answer = { _ in json(500, "{\"error\":\"" + String(repeating: "e", count: 3 * 1024 * 1024) + "\"}") }
        let failed = await refusal(try await api().hosts())
        XCTAssertEqual(500, failed?.status)
        XCTAssertEqual("", failed?.code)
    }

    /// A cookie one answer sets is neither kept nor sent, by the same client or the next.
    func testNoCookieAnAnswerSetsIsSentWithTheNextRequest() async throws {
        hub.answer = { _ in json(200, #"{"hosts":[]}"#, headers: ["Set-Cookie": "sid=abc123; Path=/; Max-Age=3600"]) }
        let one = api()
        _ = try await one.hosts()
        _ = try await one.hosts()
        _ = try await one.panes()
        _ = try await api().hosts()
        XCTAssertEqual(4, seen.count)
        for r in seen { XCTAssertNil(r.header("Cookie"), r.uri) }
        XCTAssertNil(HTTPCookieStorage.shared.cookies?.first { $0.name == "sid" })
    }

    /// An answer is not kept either: the same question is asked of the hub again.
    func testNoAnswerIsCached() async throws {
        hub.answer = { _ in json(200, #"{"hosts":[]}"#, headers: ["Cache-Control": "max-age=3600"]) }
        let one = api()
        _ = try await one.hosts()
        _ = try await one.hosts()
        XCTAssertEqual(2, seen.count)
    }

    /// A header's value with a line break in it would be a second header: nothing is sent.
    func testAHeaderThatCannotBeOneIsNeverSent() async throws {
        let odd = Api(baseUrl: hub.url, token: token, userAgent: "test\r\nX-Injected: 1")
        let e = await refusal(try await odd.hosts())
        XCTAssertEqual("bad_answer", e?.code)
        let none = Api(baseUrl: "not a url", token: token, userAgent: "test")
        let offline = await refusal(try await none.hosts())
        XCTAssertEqual("offline", offline?.code)
        XCTAssertTrue(seen.isEmpty)
    }

    /// What the app's fixture and these tests rely on: the transport is the only way out.
    func testEveryCallGoesThroughTheTransportItWasGiven() async throws {
        final class Recorder: Transport, @unchecked Sendable {
            private let lock = NSLock()
            private var requests: [HTTPRequest] = []
            var seen: [HTTPRequest] {
                lock.lock()
                defer { lock.unlock() }
                return requests
            }
            private func record(_ request: HTTPRequest) {
                lock.lock()
                requests.append(request)
                lock.unlock()
            }
            func send(_ request: HTTPRequest) async throws -> HTTPResponse {
                record(request)
                if request.url.path.hasSuffix("/events") { return HTTPResponse(status: 200, body: Data(#"{"events":[],"next":3}"#.utf8)) }
                if request.url.path.hasSuffix("/files/a.txt") { return HTTPResponse(status: 200, headers: ["content-type": "Text/Plain; charset=utf-8"], body: Data("a".utf8)) }
                return HTTPResponse(status: 200, headers: ["etag": "\"t\""], body: Data(#"{"hosts":[]}"#.utf8))
            }
        }
        let recorder = Recorder()
        let api = Api(baseUrl: "https://hub.example.com", token: token, userAgent: "test", transport: recorder)
        _ = try await api.hosts()
        _ = try await api.events(nil, wait: 30)
        _ = try await api.events(3, wait: 55)
        let file = try await api.readFile("alice-laptop/work/0.0", name: "a.txt")
        XCTAssertEqual("text/plain", file.type)
        _ = try await api.transcribe(Clip.wav(Data(count: 16000)))
        let sent = recorder.seen
        XCTAssertEqual(["https://hub.example.com/v1/hosts", "https://hub.example.com/v1/events?wait=30&limit=50",
                        "https://hub.example.com/v1/events?wait=55&limit=50&after=3",
                        "https://hub.example.com/v1/panes/alice-laptop/work/0.0/files/a.txt", "https://hub.example.com/v1/transcribe"],
                       sent.map { $0.url.absoluteString })
        XCTAssertTrue(sent.allSatisfy { $0.headers["Authorization"] == "Bearer \(token)" && $0.headers["User-Agent"] == "test" })
        // JSON is read up to two megabytes, a file up to eight; a long poll outlasts its wait, a clip the transcriber.
        XCTAssertEqual([Api.maxBody, Api.maxBody, Api.maxBody, 8 * 1024 * 1024, Api.maxBody], sent.map { $0.maxBody })
        XCTAssertEqual([40, 40, 65, 60, 95], sent.map { $0.timeout })
        XCTAssertEqual("application/json", sent[0].headers["Accept"])
        XCTAssertNil(sent[3].headers["Accept"])
        XCTAssertEqual("audio/wav", sent[4].headers["Content-Type"])
    }
}

/// The real transport with every request's time limit cut to `seconds`.
private struct Hurried: Transport {
    let seconds: TimeInterval
    private let inner = URLSessionTransport()
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var r = request
        r.timeout = min(r.timeout, seconds)
        return try await inner.send(r)
    }
}
