import XCTest
@testable import MuxwayProtocol

final class JsonTests: XCTestCase {
    private let pane = #"""
        {"host":"alice-laptop","address":"alice-laptop/work/1.0","session":"work",
        "window_index":1,"window":"logs","pane_index":0,"pane_id":"%3","width":100,"height":30,
        "title":"bu\u0007ild","command":"bash","mode":"write","alias":"logs",
        "attention":{"kind":"permission","at":1767225600,"text":"Claude needs \u001b[1myou"}}
        """#

    /// The one element of a list that must hold exactly one.
    private func single<T>(_ list: [T], file: StaticString = #filePath, line: UInt = #line) throws -> T {
        XCTAssertEqual(1, list.count, file: file, line: line)
        return try XCTUnwrap(list.first, file: file, line: line)
    }

    private func object(_ s: String) -> WireValue? { WireValue.object(of: Data(s.utf8)) }

    private func host(_ fields: String) throws -> MuxwayProtocol.Host {
        try single(try Json.hosts(#"{"hosts":[{"name":"alice-laptop","online":true\#(fields)}]}"#))
    }

    func testPanesCarryModeAliasAndCleanAttention() throws {
        let p = try single(try Json.panes(#"{"panes":[\#(pane)]}"#))
        XCTAssertTrue(p.writable)
        XCTAssertEqual("logs", p.label)
        XCTAssertEqual("build", p.title)
        XCTAssertEqual("permission", p.attention?.kind)
        XCTAssertEqual("Claude needs you", p.attention?.text)
        XCTAssertEqual("%3", p.paneId)
    }

    func testAPaneIdOutsideTmuxsGrammarIsNone() throws {
        for bad in ["3", #"%3\u0007"#, "%" + String(repeating: "9", count: 40), "../x", ""] {
            let p = try single(try Json.panes(#"{"panes":[{"session":"work","pane_id":"\#(bad)","mode":"read"}]}"#))
            XCTAssertEqual("", p.paneId, bad)
        }
        XCTAssertEqual("%12", try Json.read(#"{"pane":{"session":"work","pane_id":"%12"},"content":""}"#, etag: "").pane.paneId)
    }

    func testAPaneWithoutAliasIsNamedByItsPlace() throws {
        let p = try single(try Json.panes(#"{"panes":[{"session":"work","window_index":2,"pane_index":1,"mode":"read"}]}"#))
        XCTAssertEqual("work/2.1", p.label)
        XCTAssertEqual("work/2.1", p.name)
        XCTAssertEqual(false, p.writable)
        XCTAssertNil(p.attention)
    }

    func testTheCursorTheTrimmedRowsAndThePreviewFlagAreReadWhenGiven() throws {
        let p = try single(try Json.panes(#"{"panes":[{"session":"work","width":80,"height":24,"cursor_x":3,"cursor_y":24}]}"#))
        XCTAssertEqual(3, p.cursorX)
        XCTAssertEqual(24, p.cursorY)
        XCTAssertEqual(0, try single(try Json.panes(#"{"panes":[{"session":"work"}]}"#)).cursorY)
        let r = try Json.read(#"{"pane":{"session":"work","height":30},"content":"$ ","trimmed":29}"#, etag: "")
        XCTAssertEqual(29, r.trimmed)
        XCTAssertEqual(1, r.screenRows)
        XCTAssertEqual(0, try Json.read(#"{"pane":{"session":"work","height":30},"content":"$ "}"#, etag: "").trimmed)
        XCTAssertEqual(true, try host(#","preview":true"#).preview)
        XCTAssertEqual(false, try host("").preview)
    }

    func testTheMouseFlagIsNullUntilTheHubSaysIt() throws {
        XCTAssertNil(try single(try Json.panes(#"{"panes":[{"session":"work"}]}"#)).mouse)
        XCTAssertEqual(true, try single(try Json.panes(#"{"panes":[{"session":"work","mouse":true}]}"#)).mouse)
        XCTAssertEqual(false, try single(try Json.panes(#"{"panes":[{"session":"work","mouse":false}]}"#)).mouse)
    }

    func testTheNameIsTheCleanedTitleWhenThereIsOne() throws {
        let p = try single(try Json.panes(#"{"panes":[{"session":"work","window_index":0,"pane_index":1,"alias":"logs","title":"\u001b]0;x\u0007✳ build \u001b[1mserver\u0007"}]}"#))
        XCTAssertEqual("logs", p.label)
        // The alias is the name; Claude's codename follows as the status, and the tab is the alias.
        XCTAssertEqual("logs · build server", p.name)
        XCTAssertEqual("logs", p.tab)
        let unnamed = try single(try Json.panes(#"{"panes":[{"session":"work","title":"✳ build server"}]}"#))
        XCTAssertEqual("Claude · build server", unnamed.name)
        XCTAssertEqual("build server", unnamed.tab)
    }

    func testReadContentKeepsColourAndLosesOtherControlCharacters() throws {
        let r = try Json.read(#"{"pane":\#(pane),"content":"$ make\u001b[0m\n\u0007\u001b]0;t\u0007ok\n"}"#, etag: "\"abc\"")
        XCTAssertEqual("$ make\u{1b}[0m\nok\n", r.content)
        XCTAssertEqual("\"abc\"", r.etag)
    }

    func testEventsAndCursor() throws {
        let e = try Json.events(#"""
            {"events":[{"seq":12,"at":1,"host":"alice-laptop","address":"alice-laptop/work/1.0",
            "pane_id":"%3","alias":"","kind":"done","text":"tests: 0"}],"next":12}
            """#)
        XCTAssertEqual(12, e.next)
        XCTAssertEqual("done", try single(e.events).kind)
        XCTAssertEqual(0, try Json.events(#"{"events":[],"next":0}"#).events.count)
    }

    func testAQuestionsChoicesAreReadOnlyWhenTheyFitWhatTheHubAllows() throws {
        func att(_ choices: String) throws -> [String] {
            let p = try single(try Json.panes(#"{"panes":[{"session":"work","attention":{"kind":"question","at":1,"text":"deploy?","choices":\#(choices)}}]}"#))
            return try XCTUnwrap(p.attention).choices
        }
        XCTAssertEqual(["yes", "no"], try att(#"["yes","no"]"#))
        XCTAssertEqual([], try att(#"["yes"]"#))
        XCTAssertEqual([], try att(#"["1","2","3","4","5","6","7","8","9"]"#))
        XCTAssertEqual([], try att(#"["yes","\#(String(repeating: "x", count: 41))"]"#))
        XCTAssertEqual([], try att(#"["yes","a|b"]"#))
        XCTAssertEqual([], try att(#"["yes","no\u0007"]"#))
        XCTAssertEqual([], try att(#"["yes","yes"]"#))
        let done = try single(try Json.panes(#"{"panes":[{"session":"work","attention":{"kind":"done","at":1,"text":""}}]}"#))
        XCTAssertEqual([], try XCTUnwrap(done.attention).choices)
        let e = try Json.events(#"{"events":[{"seq":1,"at":1,"address":"alice-laptop/work/1.0","kind":"question","text":"deploy?","choices":["yes","no","later"]}],"next":1}"#)
        XCTAssertEqual(["yes", "no", "later"], try single(e.events).choices)
        let inbox = try Json.inbox(#"{"inbox":[{"session":"work","window_index":0,"pane_index":0,"mode":"write","attention":{"kind":"question","at":5,"text":"deploy?","choices":["yes","no"]}}],"count":1}"#)
        XCTAssertEqual("deploy?", try single(inbox).attention?.text)
        XCTAssertEqual(true, try host(#","ask":true"#).ask)
        XCTAssertEqual(false, try host("").ask)
        XCTAssertEqual(#"{"choice":"yes"}"#, Json.choice("yes"))
    }

    func testTheRenameFlagIsReadWhenGivenAndAnAliasGoesOutAsOne() throws {
        XCTAssertEqual(true, try host(#","rename":true"#).rename)
        XCTAssertEqual(false, try host("").rename)
        XCTAssertEqual(#"{"alias":"review"}"#, Json.alias("review"))
        XCTAssertEqual(#"{"alias":""}"#, Json.alias(""))
        XCTAssertEqual("review", try Json.resized(#"{"pane":{"session":"work","alias":"review"}}"#).pane.alias)
    }

    func testGarbageIsABadAnswerNotACrash() {
        for body in ["", "x", "[]", "{\"panes\":[1]}", "{\"panes\":{}}", "{\"pane\":\"s\"}"] {
            // As the Kotlin test has it: the listing, then the read, and one of the two refuses.
            XCTAssertThrowsError(try { _ = try Json.panes(body); _ = try Json.read(body, etag: "") }(), body) {
                XCTAssertEqual("bad_answer", ($0 as? ApiError)?.code, body)
            }
        }
        XCTAssertEqual("", Json.error("not json"))
        XCTAssertEqual("unauthorized", Json.error(#"{"error":"unauthorized"}"#))
    }

    func testAdminLogAndClientsAreReadAndCleaned() throws {
        XCTAssertTrue(try Json.admin(#"{"id":"a","admin":true}"#))
        XCTAssertFalse(try Json.admin(#"{"id":"a"}"#))
        let log = try single(try Json.log(#"{"records":[{"seq":7,"at":1767229300,"level":"WARN","msg":"refused\u001b[31m","attrs":{"addr":"203.0.113.9"}}],"next":7}"#))
        XCTAssertEqual("refused", log.msg)
        XCTAssertEqual("203.0.113.9", log.attrs["addr"])
        XCTAssertTrue(log.warning)
        let clients = try Json.clients(#"""
            {"tokens":[{"id":"0ddba4b5","name":"phone"}],"users":[{"id":"1c6eb20e","email":"alice@example.com"}],
               "clients":[{"kind":"session","id":"Xq3kP0aZ","client":"web","principal":"1c6eb20e","addr":"198.51.100.7","since":1,"seen":2},
                          {"kind":"bearer","client":"muxway-android","principal":"0ddba4b5","addr":"198.51.100.8","since":1,"seen":2}]}
            """#)
        XCTAssertEqual(["alice@example.com", "phone"], clients.map { $0.who })
        XCTAssertEqual([true, false], clients.map { $0.endable })
    }

    func testAListingKeepsOnlyNamesAShellCanTakeWholeAndIsCapped() throws {
        let many = (1...2100).map { #"{"name":"f\#($0)","kind":"file"}"# }.joined(separator: ",")
        let l = try Json.listing(#"{"path":"/home/alice/work","entries":[{"name":"docs","kind":"dir"},{"name":"bad\u0007","kind":"file"},{"name":"","kind":"file"},{"name":"sock","kind":"weird"},\#(many)],"truncated":true}"#)
        XCTAssertEqual("/home/alice/work", l.path)
        XCTAssertEqual(Names.maxEntries, l.entries.count)
        XCTAssertEqual(Entry(name: "docs", kind: "dir"), l.entries[0])
        XCTAssertEqual(Entry(name: "sock", kind: "other"), l.entries[1])
        XCTAssertEqual(Entry(name: "f1", kind: "file"), l.entries[2])
        XCTAssertTrue(l.truncated)
    }

    func testCwdAndTheDirFlagAreReadWhenGivenAndAHostileCwdIsNot() throws {
        XCTAssertEqual("/home/alice/work", try single(try Json.panes(#"{"panes":[{"session":"work","cwd":"/home/alice/work"}]}"#)).cwd)
        XCTAssertNil(try single(try Json.panes(#"{"panes":[{"session":"work"}]}"#)).cwd)
        XCTAssertNil(try single(try Json.panes(#"{"panes":[{"session":"work","cwd":"/x\u001b[2J"}]}"#)).cwd)
        XCTAssertTrue(try host(#","dir":true"#).dir)
        XCTAssertFalse(try host("").dir)
    }

    func testTheLaterMarkItsTimeAndTheHostsFlagAreReadWhenGivenAndTheBodyIsOneBoolean() throws {
        let p = try single(try Json.panes(#"{"panes":[{"session":"work","later":true,"later_at":1767225600,"attention":{"kind":"done","at":1767225500,"text":"x"}}]}"#))
        XCTAssertTrue(p.later)
        XCTAssertEqual(1767225600, p.laterAt)
        XCTAssertEqual("done", p.attention?.kind)
        let awake = try single(try Json.panes(#"{"panes":[{"session":"work","later_at":-5}]}"#))
        XCTAssertFalse(awake.later)
        XCTAssertEqual(0, awake.laterAt)
        let bare = try single(try Json.inbox(#"{"inbox":[{"session":"work","later":true,"later_at":7}],"count":1}"#))
        XCTAssertTrue(bare.later)
        XCTAssertNil(bare.attention)
        XCTAssertEqual(true, try host(#","later":true"#).later)
        XCTAssertEqual(false, try host("").later)
        XCTAssertEqual(#"{"later":true}"#, Json.later(true))
        XCTAssertEqual(#"{"later":false}"#, Json.later(false))
    }

    func testAMailboxKeepsLinesSpacesTabsDropsAnOriginTheProtocolDoesNotSpellAndReadsTheMarks() throws {
        let box = try Json.mailbox(#"""
            {"mail":[
            {"id":7,"at":100,"actor":{"id":"0ddba4b5","name":"re\u0007viewer"},"from":{"host":"alice-laptop","address":"alice-laptop/work/1.0","pane_id":"%3","alias":"review"},"text":"run\tthe tests\non the branch\u001b[1m","read_at":160,"replied":true},
            {"id":8,"at":200,"actor":{"name":"alice"},"from":null,"text":"ok","reply_to":7},
            {"id":9,"at":300,"actor":{"name":"x"},"from":{"host":"alice-laptop","address":"../../etc","pane_id":"%4"},"text":"bad origin"}
            ]}
            """#)
        XCTAssertEqual(3, box.count)
        XCTAssertEqual("reviewer", box[0].actor)
        XCTAssertEqual("alice-laptop/work/1.0", box[0].from?.address)
        XCTAssertEqual("%3", box[0].from?.paneId)
        XCTAssertEqual("run     the tests\non the branch", box[0].text)
        XCTAssertFalse(box[0].unread)
        XCTAssertTrue(box[0].replied)
        XCTAssertNil(box[1].from)
        XCTAssertTrue(box[1].unread)
        XCTAssertEqual(7, box[1].replyTo)
        XCTAssertNil(box[2].from)
        XCTAssertEqual(0, box[2].replyTo)
        XCTAssertTrue(try Json.mailbox(#"{"mail":null}"#).isEmpty)
        XCTAssertEqual(7, try Json.mailed(#"{"mail":{"id":7,"at":1767225600}}"#))
        XCTAssertThrowsError(try Json.mailed(#"{"ok":true}"#)) { XCTAssertTrue($0 is ApiError) }
    }

    func testTheFeedLeavesOutAnEntryWithoutADestinationAndCutsTextsAndNames() throws {
        let talk = try Json.talk(#"""
            {"talk":[
            {"seq":42,"at":1,"actor":{"name":"reviewer"},"from":{"host":"alice-laptop","address":"alice-laptop/work/1.0","pane_id":"%3"},"to":{"host":"bob-desktop","address":"bob-desktop/work/0.0","pane_id":"%5"},"kind":"text","bytes":13,"text":"run the tests"},
            {"seq":43,"at":2,"actor":{"name":"alice"},"from":null,"to":{"host":"alice-laptop","address":"alice-laptop/@review","pane_id":"%3"},"kind":"mail","bytes":500,"text":"\#(String(repeating: "m", count: 300))","id":7,"reply_to":3},
            {"seq":44,"at":3,"actor":{"name":"x"},"from":null,"to":{"address":"nowhere"},"kind":"mail","text":"lost"},
            {"seq":45,"at":4,"actor":{"name":"\#(String(repeating: "n", count: 80))"},"to":{"host":"alice-laptop","address":"alice-laptop/work/1.0","pane_id":"%3"},"kind":"an\u0007swer\u0000\#(String(repeating: "k", count: 20))","text":"yes"}
            ],"next":45}
            """#)
        XCTAssertEqual([42, 43, 45], talk.map { $0.seq })
        XCTAssertEqual("alice-laptop/work/1.0", talk[0].from?.address)
        XCTAssertEqual("bob-desktop/work/0.0", talk[0].to.address)
        XCTAssertEqual(13, talk[0].bytes)
        XCTAssertNil(talk[1].from)
        XCTAssertEqual(200, talk[1].text.utf16.count)
        XCTAssertEqual(7, talk[1].id)
        XCTAssertEqual(3, talk[1].replyTo)
        XCTAssertEqual(64, talk[2].actor.utf16.count)
        XCTAssertEqual(16, talk[2].kind.utf16.count)
        XCTAssertTrue(talk[2].kind.hasPrefix("answer"))
        XCTAssertNil(talk[2].from)
        XCTAssertTrue(try Json.talk(#"{"talk":null,"next":0}"#).isEmpty)
        XCTAssertEqual(true, try host(#","mail":true"#).mail)
        XCTAssertEqual(false, try host("").mail)
    }

    func testATextSaysBriefOnlyWhenAskedAndAKeyNever() throws {
        // The field with the flag, none without: a hub that does not know it refuses the text.
        let with = try XCTUnwrap(object(Json.text("why did the build fail", brief: true)))
        XCTAssertEqual(.bool(true), with["brief"])
        XCTAssertEqual(.string("why did the build fail"), with["text"])
        XCTAssertNil(try XCTUnwrap(object(Json.text("why did the build fail")))["brief"])
        XCTAssertNil(try XCTUnwrap(object(Json.text("y", client: "Pixel 9")))["brief"])
        XCTAssertFalse(Json.key("Enter").contains("brief"))
        XCTAssertEqual(true, try host(#","brief":true"#).brief)
        XCTAssertEqual(false, try host("").brief)
    }

    func testAPaneCarriesWhenItsTurnEndedAndAResizeTheHostsWordThatItIsHeld() throws {
        let base = #""host":"alice-laptop","address":"alice-laptop/work/1.0","session":"work","window_index":1,"pane_index":0,"command":"claude","mode":"write""#
        XCTAssertEqual(1767225600, try single(try Json.panes(#"{"panes":[{\#(base),"done_at":1767225600}]}"#)).doneAt)
        XCTAssertEqual(0, try single(try Json.panes(#"{"panes":[{\#(base)}]}"#)).doneAt)
        XCTAssertEqual(0, try single(try Json.panes(#"{"panes":[{\#(base),"done_at":-5}]}"#)).doneAt)
        XCTAssertEqual(0, try single(try Json.panes(#"{"panes":[{\#(base),"done_at":"soon"}]}"#)).doneAt)
        XCTAssertTrue(try Json.resized(#"{"pane":{\#(base)},"held":true}"#).held)
        // Absent where the size was given, and from an agent that never says.
        XCTAssertFalse(try Json.resized(#"{"pane":{\#(base)}}"#).held)
        XCTAssertFalse(try Json.resized(#"{"pane":{\#(base)},"held":"yes"}"#).held)
    }

    func testASizedLayoutSaysMoveOnlyWhenAskedAndTheAnswerSaysWhenItWasDropped() async throws {
        let layout = "0000,60x36,0,0[60x20,0,0,0,60x15,0,21,1]"
        // The field with the flag, none without: a hub that does not know it refuses the body.
        let with = try XCTUnwrap(object(Json.size(60, rows: 36, window: true, layout: layout, move: true)))
        XCTAssertEqual(.bool(true), with["move"])
        XCTAssertEqual(.string(layout), with["layout"])
        XCTAssertEqual(.string("window"), with["scope"])
        XCTAssertNil(try XCTUnwrap(object(Json.size(60, rows: 36, window: true, layout: layout)))["move"])
        // Move goes with a layout and the window scope: a size alone, a zoom and a pane fit never carry it.
        XCTAssertNil(try XCTUnwrap(object(Json.size(60, rows: 36, window: true, move: true)))["move"])
        XCTAssertNil(try XCTUnwrap(object(Json.size(60, rows: 36, window: true, zoom: true, move: true)))["move"])
        XCTAssertNil(try XCTUnwrap(object(Json.size(60, rows: 36, layout: layout, move: true)))["move"])
        XCTAssertNil(try XCTUnwrap(object(Json.arrange(layout)))["move"])
        await assertInvalid(try await Api(baseUrl: "http://127.0.0.1:1", token: "t", userAgent: "test")
            .resize("alice-laptop/work/0.0", cols: 60, rows: 36, window: true, move: true))
        // The host says it works this way; one that does not is read as the old rule.
        XCTAssertTrue(try host(#","move":true"#).move)
        XCTAssertFalse(try host("").move)
        let pane = #"{"address":"alice-laptop/work/0.0","host":"alice-laptop","session":"work","window_index":0,"pane_index":0}"#
        XCTAssertTrue(try Json.resized(#"{"pane":\#(pane),"layout_dropped":true}"#).layoutDropped)
        XCTAssertFalse(try Json.resized(#"{"pane":\#(pane)}"#).layoutDropped)
        XCTAssertFalse(try Json.resized(#"{"pane":\#(pane),"layout_dropped":"yes"}"#).layoutDropped)
    }

    func testAShareIsReadWithItsPasswordOnceAndOnlyWithAnIdAndALinkTheProtocolSpells() throws {
        let s = try Json.share(#"{"share":{"id":"3nK_abc","url":"https://hub.example.com/s/3nK_abc","password":"aaaa-bbbb-2222","expires":1767225600,"host":"alice-laptop","pane_id":"%3","address":"alice-laptop/work/0.0","watching":2}}"#)
        XCTAssertEqual("3nK_abc", s.id)
        XCTAssertEqual("https://hub.example.com/s/3nK_abc", s.url)
        XCTAssertEqual("aaaa-bbbb-2222", s.password)
        XCTAssertEqual(1767225600, s.expires)
        XCTAssertEqual("%3", s.paneId)
        XCTAssertEqual(2, s.watching)
        let list = try Json.shares(#"""
            {"shares":[
            {"id":"ok-1","url":"javascript:alert(1)","expires":1},
            {"id":"../x","url":"https://hub.example.com/s/x","expires":2},
            {"id":"two","url":"http://hub.example.com/s/two","expires":-5,"watching":-1}
            ]}
            """#)
        XCTAssertEqual(["ok-1", "two"], list.map { $0.id })
        XCTAssertEqual("", list[0].url)
        XCTAssertEqual("", list[0].password)
        XCTAssertEqual(0, list[1].expires)
        XCTAssertEqual(0, list[1].watching)
        XCTAssertTrue(try Json.shares(#"{"shares":null}"#).isEmpty)
        XCTAssertThrowsError(try Json.share(#"{"share":{"id":"bad id","url":"https://hub.example.com/s/x"}}"#)) { XCTAssertTrue($0 is ApiError) }
        XCTAssertEqual(1, try single(try Json.panes(#"{"panes":[{"session":"work","shared":1}]}"#)).shared)
        XCTAssertEqual(0, try single(try Json.panes(#"{"panes":[{"session":"work"}]}"#)).shared)
        XCTAssertEqual(0, try single(try Json.panes(#"{"panes":[{"session":"work","shared":-3}]}"#)).shared)
        // The only pane of its session, which a close ends; absent or odd is not.
        XCTAssertTrue(try single(try Json.panes(#"{"panes":[{"session":"work","last":true}]}"#)).last)
        XCTAssertFalse(try single(try Json.panes(#"{"panes":[{"session":"work"}]}"#)).last)
        XCTAssertFalse(try single(try Json.panes(#"{"panes":[{"session":"work","last":"yes"}]}"#)).last)
        let body = try XCTUnwrap(object(Json.shareBody(3600, password: "aaaa-bbbb-2222")))
        XCTAssertEqual(.int(3600), body["ttl"])
        XCTAssertEqual(.string("aaaa-bbbb-2222"), body["password"])
        guard case let .object(fields) = body else { return XCTFail("no object") }
        XCTAssertEqual(2, fields.count)
    }

    // Not in the Kotlin tests: JSON's `true` is not the number 1, and 1 is not `true`, on every
    // platform's Foundation, in what is read and in what is written.
    func testABooleanIsNeverReadAsANumberNorANumberAsABoolean() throws {
        let h = try single(try Json.hosts(#"{"hosts":[{"name":"alice-laptop","online":1,"sessions":0,"close":1.0,"keys":true,"preview":"1"}]}"#))
        XCTAssertFalse(h.online)
        XCTAssertFalse(h.sessions)
        XCTAssertFalse(h.close)
        XCTAssertFalse(h.preview)
        XCTAssertEqual(0, h.keys)
        let real = try single(try Json.hosts(#"{"hosts":[{"name":"alice-laptop","online":true,"sessions":false,"keys":3}]}"#))
        XCTAssertTrue(real.online)
        XCTAssertFalse(real.sessions)
        XCTAssertEqual(3, real.keys)
        let p = try single(try Json.panes(#"{"panes":[{"session":"work","mouse":1,"later":1,"last":1,"width":true,"height":false,"activity":true,"shared":true,"later_at":true}]}"#))
        XCTAssertEqual(false, p.mouse)
        XCTAssertFalse(p.later)
        XCTAssertFalse(p.last)
        XCTAssertEqual([0, 0, 0], [p.width, p.height, p.shared])
        XCTAssertEqual([0, 0], [p.activity, p.laterAt])
        XCTAssertFalse(try Json.resized(#"{"pane":{"session":"work"},"held":1,"layout_dropped":1}"#).held)
        XCTAssertFalse(try Json.admin(#"{"admin":1}"#))
        // A tile's index is a number: `true` is no leaf, and a weight that is `true` is no weight.
        let a = "alice-laptop/work/0.0", b = "alice-laptop/work/0.1"
        let odd = try Json.desk(#"{"desk":{"view":"panes","panes":["\#(a)","\#(b)"],"arrangement":"custom","tree":{"kind":"h","key":"r","children":[true,1]},"weights":{"r":[true,0.5]}}}"#)
        XCTAssertNil(odd.tree)
        XCTAssertTrue(odd.weights.isEmpty)
        let fine = try Json.desk(#"{"desk":{"view":"panes","panes":["\#(a)","\#(b)"],"arrangement":"custom","tree":{"kind":"h","key":"r","children":[0,1]},"weights":{"r":[0.25,0.75]}}}"#)
        XCTAssertEqual(.split(horizontal: true, children: [.leaf(index: 0), .leaf(index: 1)], key: "r"), fine.tree)
        XCTAssertEqual(["r": [0.25, 0.75]], fine.weights)
        // Written: a flag is `true`, a count is a number, and each reads back as what it was.
        XCTAssertEqual(#"{"text":"y","brief":true}"#, Json.text("y", brief: true))
        XCTAssertEqual(#"{"cols":80,"rows":24,"scope":"window","zoom":true}"#, Json.size(80, rows: 24, window: true, zoom: true))
        XCTAssertEqual(#"{"mouse":{"button":"wheelup","x":1,"y":1,"count":2}}"#, Json.mouse("wheelup", x: 1, y: 1, count: 2))
        let any = try JSONSerialization.jsonObject(with: Data(Json.size(1, rows: 1, window: true, zoom: true).utf8)) as? [String: Any]
        XCTAssertEqual(true, any?["zoom"] as? Bool)
        XCTAssertEqual(1, any?["cols"] as? Int)
        let written = try XCTUnwrap(object(Json.deskBody(fine)))
        XCTAssertEqual(.array([.double(0.25), .double(0.75)]), written["weights"]?["r"])
        XCTAssertEqual(.array([.int(0), .int(1)]), written["tree"]?["children"])
    }
}
