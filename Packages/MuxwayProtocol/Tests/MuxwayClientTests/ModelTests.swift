import XCTest
@testable import MuxwayClient
import MuxwayProtocol

/// The app's model against the fixture hub: what is listed, what is opened, what is sent, and
/// what is refused before a request is made.
@MainActor
final class ModelTests: XCTestCase {
    private func make(_ scenario: String = "demo", token: String = FixtureHub.token) -> (AppModel, FixtureHub, MemoryTokens) {
        let hub = FixtureHub(scenario)
        let tokens = MemoryTokens()
        let model = AppModel(tokens: tokens, store: MemoryStore(), debug: false, model: "iPhone", userAgent: "muxway-ios/test", transport: hub)
        XCTAssertNil(model.saveHub(id: nil, name: "home", url: FixtureHub.url, token: token))
        return (model, hub, tokens)
    }

    private func wait(_ what: String, _ ok: @MainActor () -> Bool) async {
        for _ in 0..<300 {
            if ok() { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("timed out waiting for \(what)")
    }

    private let claude = "alice-laptop/work/1.0"
    private let shell = "alice-laptop/work/1.1"
    private let readOnly = "build-box/ci/1.0"

    private func key(_ model: AppModel, _ address: String) -> String { Keys.make(model.conns[0].id, address) }

    func testAHubIsListedWithItsHostsAndPanes() async {
        let (model, _, _) = make()
        await model.listAll()
        XCTAssertEqual(model.hosts.map(\.name), ["alice-laptop", "build-box"])
        XCTAssertEqual(model.panes.count, 7)
        XCTAssertTrue(model.panes.allSatisfy { $0.hub == model.conns[0].id })
        XCTAssertEqual(model.parked.count, 2)
        XCTAssertEqual(model.waitingCount, 2)
        XCTAssertNil(model.conns[0].listError)
    }

    func testARefusedTokenIsDeletedAndNothingRetriesIt() async {
        let (model, hub, tokens) = make(token: "wrong-token")
        let id = model.conns[0].id
        await model.listAll()
        XCTAssertTrue(model.conns.isEmpty)
        XCTAssertFalse(tokens.has(hub: id))
        XCTAssertEqual(model.section, .settings)
        XCTAssertNotNil(model.notice)
        XCTAssertFalse(model.notice?.contains("wrong-token") ?? true)
        let asked = hub.seen.count
        await model.listAll()
        model.refreshList()
        XCTAssertEqual(hub.seen.count, asked, "a refused token must not be sent again")
    }

    func testOpeningAPaneReadsIt() async {
        let (model, _, _) = make()
        await model.listAll()
        model.openPane(key(model, claude))
        XCTAssertTrue(model.viewOpen)
        XCTAssertEqual(model.view.tiles, [key(model, claude)])
        await wait("the first frame") { model.state(self.key(model, self.claude)).read }
        XCTAssertTrue(model.state(key(model, claude)).content.contains("add an index on users.email"))
        XCTAssertEqual(model.state(key(model, claude)).pane?.paneId, "%1")
    }

    private let codex = "alice-laptop/work/1.2"

    func testThePaneThatTookAClosedPanesAddressOpens() async {
        let (model, hub, _) = make()
        await model.listAll()
        let at = key(model, shell)
        model.openPane(at)
        await wait("the shell's frame") { model.state(at).read }
        XCTAssertEqual(model.state(at).pane?.paneId, "%2")
        model.back()
        // `exit` in the shell: the host renumbers codex from 1.2 to 1.1.
        hub.exit(shell)
        await model.listAll()
        XCTAssertEqual(model.view.tiles, [], "the closed pane's tile is gone")
        XCTAssertNil(model.states[at], "and nothing of it is remembered at its address")
        XCTAssertEqual(model.pane(at)?.paneId, "%3")
        model.openPane(at)
        await wait("the frame of the pane now there") { model.state(at).read }
        XCTAssertTrue(model.state(at).content.contains("refactor the api"))
        XCTAssertEqual(model.state(at).pane?.paneId, "%3")
        await model.listAll()
        await model.pollOnce(at)
        XCTAssertEqual(model.view.tiles, [at], "the tile stays open")
        XCTAssertTrue(model.viewOpen)
    }

    func testAPaneClosedFromTheAppLeavesItsAddressToTheNextOne() async {
        let (model, _, _) = make()
        await model.listAll()
        let at = key(model, shell)
        model.openPane(at)
        await wait("the shell's frame") { model.state(at).read }
        model.closePane(at)
        await wait("the listing without it") { model.panes.count == 6 }
        model.openPane(at)
        await wait("the frame of the pane now there") { model.states[at]?.read == true }
        XCTAssertEqual(model.state(at).pane?.paneId, "%3")
        await model.listAll()
        XCTAssertEqual(model.view.tiles, [at])
    }

    func testWhatIsRememberedOfAPaneFollowsItToItsNewAddress() async {
        let (model, hub, _) = make()
        await model.listAll()
        let c = model.conns[0]
        let old = key(model, codex), next = key(model, shell)
        // Read once, then no tile: its frame and its id stay remembered at its address.
        model.openPane(old)
        await wait("codex's frame") { model.state(old).read }
        model.openPane(key(model, claude))
        model.togglePicked(old)
        model.noteKind(c, Event(seq: 1, at: 0, host: "alice-laptop", address: codex, paneId: "%3", alias: "", kind: "working", text: ""))
        model.noteKind(c, Event(seq: 2, at: 0, host: "alice-laptop", address: shell, paneId: "%2", alias: "", kind: "done", text: ""))
        hub.exit(shell)
        await model.listAll()
        XCTAssertNil(model.states[old])
        XCTAssertEqual(model.states[next]?.paneId, "%3")
        XCTAssertTrue(model.states[next]?.content.contains("refactor the api") ?? false)
        XCTAssertEqual(model.picked, [next])
        XCTAssertEqual(model.lastKind[next], "working", "the event is the pane's, not the address's")
        XCTAssertNil(model.lastKind[old])
        XCTAssertEqual(model.status(model.pane(next)!), .working)
        XCTAssertEqual(model.view.tiles, [key(model, claude)], "another pane's tile is left alone")
        model.openPane(next)
        await model.pollOnce(next)
        await model.listAll()
        XCTAssertEqual(model.view.tiles, [next])
    }

    func testAnEventAheadOfTheListingIsNotOverwrittenByTheOlderOne() async {
        let (model, hub, _) = make()
        await model.listAll()
        let c = model.conns[0]
        model.noteKind(c, Event(seq: 1, at: 0, host: "alice-laptop", address: codex, paneId: "%3", alias: "", kind: "working", text: ""))
        hub.exit(shell)
        // The host already says codex is at 1.1; the listing still has it at 1.2.
        model.noteKind(c, Event(seq: 2, at: 0, host: "alice-laptop", address: shell, paneId: "%3", alias: "", kind: "done", text: ""))
        XCTAssertNil(model.lastKind[key(model, codex)])
        await model.listAll()
        XCTAssertEqual(model.lastKind[key(model, shell)], "done")
    }

    func testAStaleStateIsDroppedWhenItsAddressIsOpenedBeforeAListingSettledIt() async {
        let (model, _, _) = make()
        await model.listAll()
        let at = key(model, shell)
        model.state(at).paneId = "%9"
        model.openPane(at)
        await wait("the frame") { model.states[at]?.read == true }
        XCTAssertEqual(model.state(at).pane?.paneId, "%2")
        XCTAssertEqual(model.view.tiles, [at])
    }

    func testTypingSendsTheTextThenEnterAndTakesTheFrame() async {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, shell)
        model.openPane(k)
        await wait("the first frame") { model.state(k).read }
        XCTAssertTrue(model.type(k, text: "echo hi\u{1b}[31m\u{07}", enter: true))
        await wait("the echo") { model.state(k).content.contains("echo hi") && !model.state(k).busy }
        XCTAssertFalse(model.state(k).content.contains("\u{07}"))
        XCTAssertTrue(hub.seen.contains("POST /v1/panes/alice-laptop/work/1.1/input"))
        XCTAssertEqual(model.recent.first, "echo hi")
    }

    func testAReadOnlyPaneSendsNothing() async {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, readOnly)
        let before = hub.seen.filter { $0.hasPrefix("POST") }.count
        XCTAssertFalse(model.type(k, text: "rm -rf x", enter: true))
        XCTAssertFalse(model.key(k, name: "Enter"))
        model.click(k, x: 1, y: 1)
        hub.setMouse(readOnly, true)
        await model.listAll()
        model.wheel(k, up: true, x: 1, y: 1, count: 5)
        model.answer(k, choice: "yes")
        model.later(k, on: true)
        model.closePane(k)
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(hub.seen.filter { $0.hasPrefix("POST") }.count, before)
    }

    func testAKeyOutsideTheGrammarNeverLeaves() async {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, shell)
        XCTAssertFalse(model.key(k, name: "\u{1b}[A"))
        XCTAssertFalse(model.key(k, name: "C-;"))
        XCTAssertFalse(model.key(k, name: "Enter; rm"))
        XCTAssertFalse(hub.seen.contains { $0.hasPrefix("POST") })
    }

    func testTextOverTheCapIsRefusedHere() async {
        let (model, hub, _) = make()
        await model.listAll()
        XCTAssertFalse(model.type(key(model, shell), text: String(repeating: "x", count: Input.maxTextBytes + 1), enter: false))
        XCTAssertFalse(hub.seen.contains { $0.hasPrefix("POST") })
    }

    func testAnAnswerMustBeOneTheListingOffers() async {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, claude)
        model.answer(k, choice: "maybe")
        XCTAssertFalse(hub.seen.contains { $0.hasSuffix("/answer") })
        XCTAssertEqual(model.sendError, "Nothing waits there any more")
        model.answer(k, choice: "yes")
        await wait("the answer") { model.pane(k)?.attention == nil }
        XCTAssertEqual(hub.seen.filter { $0.hasSuffix("/answer") }.count, 1)
    }

    func testAnAnswerFromOutsideIsCheckedAgainstAFreshListing() async {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, claude)
        // Answered elsewhere meanwhile: the notification's action finds nothing to answer.
        model.answer(k, choice: "no")
        await wait("the first answer") { model.pane(k)?.attention == nil }
        let said = await model.answerFromOutside(k, choice: "yes")
        XCTAssertEqual(said, "Nothing waits there any more")
        XCTAssertEqual(hub.seen.filter { $0.hasSuffix("/answer") }.count, 1)
        let unlisted = await model.answerFromOutside(Keys.make(model.conns[0].id, "alice-laptop/gone/1.0"), choice: "yes")
        XCTAssertEqual(unlisted, "Nothing waits there any more")
        let readOnlySaid = await model.answerFromOutside(key(model, readOnly), choice: "yes")
        XCTAssertEqual(readOnlySaid, "Read only")
        let odd = await model.answerFromOutside("not a key", choice: "yes")
        XCTAssertEqual(odd, "Nothing waits there any more")
        XCTAssertEqual(hub.seen.filter { $0.hasSuffix("/answer") }.count, 1)
    }

    func testOutsideAnswersInOneRule() {
        let q = Attention(kind: "question", at: 1, text: "go?", choices: ["yes", "no"])
        func pane(_ mode: String, _ a: Attention?) -> Pane {
            Pane(host: "alice-laptop", address: "alice-laptop/work/1.0", session: "work", windowIndex: 1, window: "w", paneIndex: 0, paneId: "%1",
                 width: 80, height: 24, title: "", command: "zsh", mode: mode, alias: "", activity: 0, attention: a)
        }
        let k = "alice-laptop/work/1.0"
        XCTAssertEqual(try? Outside.mayAnswer([pane("write", q)], key: k, choice: "yes").get().address, k)
        XCTAssertEqual(Outside.mayAnswer([pane("write", q)], key: k, choice: "maybe"), .failure(.notOffered))
        XCTAssertEqual(Outside.mayAnswer([pane("read", q)], key: k, choice: "yes"), .failure(.readOnly))
        XCTAssertEqual(Outside.mayAnswer([pane("write", nil)], key: k, choice: "yes"), .failure(.notOffered))
        XCTAssertEqual(Outside.mayAnswer([pane("write", Attention(kind: "idle", at: 1, text: "", choices: ["yes", "no"]))], key: k, choice: "yes"), .failure(.notOffered))
        XCTAssertEqual(Outside.mayAnswer([], key: k, choice: "yes"), .failure(.unlisted))
    }

    func testALinkOpensOnlyAListedPaneAndSetsNothingElse() async {
        let (model, _, _) = make()
        await model.listAll()
        let id = model.conns[0].id
        for link in ["muxway://open?pane=\(id):alice-laptop/../../etc", "muxway://open?pane=\(id):alice-laptop/gone/1.0",
                     "muxway://open?pane=\(id):\(claude)&theme=paper", "muxway://open/x?pane=\(id):\(claude)", "muxway://open",
                     "https://hub.example.com/open?pane=\(id):\(claude)", "muxway://settings?theme=paper", "muxway://open?pane="] {
            XCTAssertNil(model.openLink(link))
            XCTAssertFalse(model.viewOpen, link)
            XCTAssertTrue(model.view.tiles.isEmpty, link)
        }
        XCTAssertEqual(model.settings.theme, "amber")
        XCTAssertNil(model.openLink("muxway://open?pane=\(id):\(claude)"))
        XCTAssertEqual(model.view.tiles, [key(model, claude)])
    }

    func testAConnectCodeNeverReplacesATokenWithoutAsking() async {
        let (model, _, tokens) = make()
        let id = model.conns[0].id
        XCTAssertNil(model.connectWithCode("muxway://connect?hub=https%3A%2F%2Fhub.example.com&token=another-token"))
        XCTAssertEqual(tokens.token(hub: id), FixtureHub.token)
        XCTAssertEqual(model.pendingCode?.hub.id, id)
        model.keepToken()
        XCTAssertNil(model.pendingCode)
        XCTAssertEqual(tokens.token(hub: id), FixtureHub.token)
        XCTAssertNil(model.connectWithCode("muxway://connect?hub=https%3A%2F%2Fhub.example.com&token=another-token"))
        XCTAssertNil(model.replaceWithCode())
        XCTAssertEqual(tokens.token(hub: id), "another-token")
    }

    func testAConnectCodeIsParsedStrictly() {
        let (model, _, _) = make("empty")
        XCTAssertNotNil(model.connectWithCode("https://hub.example.com/?hub=x&token=y"))
        XCTAssertNotNil(model.connectWithCode("muxway://connect?hub=http%3A%2F%2Fhub.example.com&token=t"))
        XCTAssertNotNil(model.connectWithCode("muxway://connect?hub=https%3A%2F%2Fhub.example.org&token=%ZZ"))
        XCTAssertNotNil(model.connectWithCode("muxway://connect?hub=https%3A%2F%2Falice%40hub.example.org&token=t"))
        XCTAssertEqual(model.settings.hubs.count, 1)
        XCTAssertNil(model.connectWithCode("muxway://connect?hub=https%3A%2F%2Fhub.example.org&token=t2"))
        XCTAssertEqual(model.settings.hubs.count, 2)
    }

    func testAHubInTheClearIsRefusedOutsideADebugBuild() {
        let (model, _, _) = make("empty")
        XCTAssertEqual(model.saveHub(id: nil, name: "", url: "http://127.0.0.1:8080", token: "t"), "Plain HTTP only to localhost")
        XCTAssertEqual(model.saveHub(id: nil, name: "", url: "http://hub.example.org", token: "t"), "Plain HTTP only to localhost")
        XCTAssertNotNil(model.saveHub(id: nil, name: "", url: "https://alice@hub.example.org", token: "t"))
        XCTAssertNotNil(model.saveHub(id: nil, name: "", url: "https://hub.example.org/?a=b", token: "t"))
        XCTAssertNotNil(model.saveHub(id: nil, name: "", url: "https://hub.example.org", token: ""))
        XCTAssertNotNil(model.saveHub(id: nil, name: "", url: "https://hub.example.org", token: "has\u{07}bell"))
        XCTAssertEqual(model.settings.hubs.count, 1)
    }

    func testTheTokenIsNeverInThePreferences() {
        let store = MemoryStore()
        let tokens = MemoryTokens()
        let model = AppModel(tokens: tokens, store: store, debug: false, model: "iPhone", userAgent: "t", transport: FixtureHub())
        XCTAssertNil(model.saveHub(id: nil, name: "home", url: FixtureHub.url, token: "s3cret-token-value"))
        var s = model.settings
        s.theme = "green"
        model.saveSettings(s)
        XCTAssertFalse(store.values.values.contains { $0.contains("s3cret-token-value") })
        XCTAssertEqual(store.values["theme"], "green")
    }

    func testTilesOpenSideBySideUpToFourAndZoom() async {
        let (model, _, _) = make()
        await model.listAll()
        let keys = model.stripPanes.map(\.key)
        XCTAssertEqual(keys.count, 5)
        model.openPane(keys[0])
        for k in keys.dropFirst() { model.addPane(k) }
        XCTAssertEqual(model.view.tiles.count, 4)
        XCTAssertEqual(model.view.focused, keys[4])
        XCTAssertTrue(model.view.tiles.contains(keys[4]), "the fifth takes the focused tile's place")
        model.setArrangement(.grid)
        XCTAssertEqual(TileLayout.place(model.view.tree, weights: model.view.weights, width: 800, height: 600).count, 4)
        let before = model.view.tiles
        model.zoom()
        XCTAssertEqual(model.view.tiles, [keys[4]])
        model.zoom()
        XCTAssertEqual(model.view.tiles, before)
        model.closeTile(keys[4])
        XCTAssertEqual(model.view.tiles.count, 3)
        model.back()
        XCTAssertFalse(model.viewOpen)
        XCTAssertEqual(model.view.tiles.count, 3, "the tiles stay for the way back")
    }

    /// Regular width: a split puts the list away, a single pane leaves it beside the view, and the
    /// toggle overrides either until the view goes from one tile to several or back.
    func testASplitIsFullScreenAndTheToggleLastsUntilTheSplitChanges() async {
        let (model, _, _) = make()
        await model.listAll()
        let keys = model.stripPanes.map(\.key)
        XCTAssertFalse(model.fullScreen, "no pane, nothing to fill the screen with")
        model.toggleFullScreen()
        XCTAssertNil(model.fullChoice, "no toggle without a pane")
        model.openPane(keys[0])
        XCTAssertFalse(model.fullScreen, "one pane: the list stays beside it")
        model.toggleFullScreen()
        XCTAssertTrue(model.fullScreen, "the toggle puts the list away for one pane too")
        model.addPane(keys[1])
        XCTAssertTrue(model.fullScreen, "a split: the list away")
        XCTAssertNil(model.fullChoice, "a split hands the choice back to the rule")
        model.toggleFullScreen()
        XCTAssertFalse(model.fullScreen, "toggled: the list back")
        model.addPane(keys[2])
        XCTAssertFalse(model.fullScreen, "still a split: the choice holds")
        model.toggleFullScreen()
        XCTAssertTrue(model.fullScreen, "toggled again: the list away")
        model.showList()
        XCTAssertFalse(model.fullScreen, "back: the list beside the view")
        model.showList()
        XCTAssertFalse(model.fullScreen)
        model.zoom()
        XCTAssertEqual(model.view.tiles.count, 1)
        XCTAssertTrue(model.fullScreen, "one pane zoomed out of a split is the split's: the list stays away")
        model.zoom()
        XCTAssertEqual(model.view.tiles.count, 3)
        XCTAssertTrue(model.fullScreen)
        model.closeTile(model.view.tiles[0])
        model.closeTile(model.view.tiles[0])
        XCTAssertEqual(model.view.tiles.count, 1)
        XCTAssertFalse(model.fullScreen, "one tile again: the list back")
        model.toggleFullScreen()
        XCTAssertTrue(model.fullScreen)
        model.closeTile(model.view.tiles[0])
        XCTAssertTrue(model.view.tiles.isEmpty)
        XCTAssertNil(model.fullChoice, "the view left: the choice gone")
        XCTAssertFalse(model.fullScreen)
    }

    func testPickedRowsOpenSideBySide() async {
        let (model, _, _) = make()
        await model.listAll()
        let keys = model.stripPanes.map(\.key)
        for k in keys { model.togglePicked(k) }
        XCTAssertEqual(model.picked.count, 4)
        model.togglePicked(keys[0])
        XCTAssertEqual(model.picked.count, 3)
        model.openPicked()
        XCTAssertEqual(model.view.tiles, Array(keys[1...3]))
        XCTAssertTrue(model.picked.isEmpty)
    }

    func testLaterParksAPaneAndWakeBringsItBack() async {
        let (model, _, _) = make()
        await model.listAll()
        let k = key(model, shell)
        model.openPane(k)
        model.later(k, on: true)
        XCTAssertTrue(model.view.tiles.isEmpty)
        await wait("the listing") { model.parked.contains { $0.key == k } && !model.listing }
        XCTAssertFalse(model.stripPanes.contains { $0.key == k })
        model.wake(k)
        await wait("the wake") { model.pane(k)?.later == false && model.view.tiles == [k] }
    }

    func testAWritableTileAsksItsHostForItsSize() async {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, "alice-laptop/docs/1.0")
        model.wake(k)
        model.measured(k, cols: 52, rows: 30)
        await wait("the fit") { model.state(k).fitted }
        XCTAssertEqual(model.state(k).pane?.width, 52)
        XCTAssertEqual(model.state(k).pane?.height, 30)
        XCTAssertEqual(model.held(k), .none)
        let resizes = hub.seen.filter { $0.hasSuffix("/resize") }.count
        model.measured(k, cols: 52, rows: 30)
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(hub.seen.filter { $0.hasSuffix("/resize") }.count, resizes, "once per size")
        // A read-only pane is never sized.
        model.measured(key(model, readOnly), cols: 40, rows: 20)
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertFalse(hub.seen.contains("POST /v1/panes/build-box/ci/1.0/resize"))
    }

    func testTwoTilesOfOneWindowShareOneFit() async {
        let (model, _, _) = make()
        await model.listAll()
        let a = key(model, claude), b = key(model, shell)
        model.openPane(a)
        model.addPane(b)
        XCTAssertEqual(model.heldTiles, [a], "the focused tile's pane carries the fit")
        model.focus(a)
        XCTAssertEqual(model.heldTiles, [b])
    }

    func testFollowingBringsEventsAndTheListing() async {
        let (model, _, _) = make()
        model.start()
        await wait("the first listing") { model.panes.count == 7 }
        let k = key(model, claude)
        model.openPane(k)
        await wait("a frame") { model.state(k).read }
        XCTAssertTrue(model.type(k, text: "1", enter: false))
        await wait("the working event") { model.lastKind[k] == "working" }
        XCTAssertEqual(model.status(model.pane(k)!), .waiting, "a question still waits while its program works")
        model.stop()
    }

    func testTheWatchReadsButMayNotWriteUntilTheOwnerSaysSo() async throws {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, shell)
        let board = Board.parse(model.boardJson())
        XCTAssertEqual(board.rows.count, 7)
        XCTAssertEqual(board.rows.first?.state, Board.waiting)
        XCTAssertTrue(board.rows.allSatisfy { $0.text.isEmpty }, "no pane text on the wrist unless the owner asked for it")

        let got1 = await model.watch(Wire.read, body: Wire.read("r1", address: k, etag: ""))
        let read = try XCTUnwrap(got1)
        XCTAssertEqual(read.path, Wire.tail)
        let tail = try XCTUnwrap(Wire.tail(read.body))
        XCTAssertTrue(tail.lines?.contains { $0.contains("git status") } ?? false)
        XCTAssertTrue(tail.writable)

        let got2 = await model.watch(Wire.key, body: Wire.key("k1", address: k, key: "Enter"))
        var answer = try XCTUnwrap(got2)
        XCTAssertEqual(Wire.done(answer.body)?.ok, false)
        XCTAssertEqual(Wire.done(answer.body)?.error, WatchGate.notAllowed)
        XCTAssertFalse(hub.seen.contains { $0.hasSuffix("/input") })

        var s = model.settings
        s.watchAnswer = true
        model.saveSettings(s)
        let got3 = await model.watch(Wire.key, body: Wire.key("k2", address: k, key: "Enter"))
        answer = try XCTUnwrap(got3)
        XCTAssertEqual(Wire.done(answer.body)?.ok, true)
        XCTAssertEqual(hub.seen.filter { $0.hasSuffix("/input") }.count, 1)
        // A repeated id answers the same and writes once.
        let got4 = await model.watch(Wire.key, body: Wire.key("k2", address: k, key: "Enter"))
        answer = try XCTUnwrap(got4)
        XCTAssertEqual(Wire.done(answer.body)?.ok, true)
        XCTAssertEqual(hub.seen.filter { $0.hasSuffix("/input") }.count, 1)
        // A key outside the watch's whitelist, a read-only pane, an unlisted one.
        let got5 = await model.watch(Wire.key, body: Wire.key("k3", address: k, key: "C-d"))
        answer = try XCTUnwrap(got5)
        XCTAssertEqual(Wire.done(answer.body)?.error, WatchGate.refused)
        let got6 = await model.watch(Wire.key, body: Wire.key("k4", address: key(model, readOnly), key: "Enter"))
        answer = try XCTUnwrap(got6)
        XCTAssertEqual(Wire.done(answer.body)?.error, WatchGate.readOnly)
        let got7 = await model.watch(Wire.answer, body: Wire.answer("a1", address: key(model, claude), choice: "maybe"))
        answer = try XCTUnwrap(got7)
        XCTAssertEqual(Wire.done(answer.body)?.error, WatchGate.refused)
        XCTAssertEqual(hub.seen.filter { $0.hasPrefix("POST") }.count, 1)
        // What is not a request is not answered.
        let unknown = await model.watch("/pane/unknown", body: Data())
        XCTAssertNil(unknown)
        let broken = await model.watch(Wire.key, body: Data("{".utf8))
        XCTAssertNil(broken)
    }

    func testSettingsSurviveAndAreClamped() {
        let store = MemoryStore(["refresh": "0", "lines": "999999", "theme": "neon", "text_size": "x", "cover": "1"])
        let s = SettingsStore(store, debug: false).load()
        XCTAssertEqual(s.refreshSeconds, 1)
        XCTAssertEqual(s.lines, 2000)
        XCTAssertEqual(s.theme, "amber")
        XCTAssertEqual(s.textSize, 12)
        XCTAssertTrue(s.cover)
        XCTAssertFalse(s.watchAnswer, "the watch may not answer until the owner says so")
        XCTAssertFalse(s.notifyText, "a notification shows no pane text until the owner says so")
        XCTAssertFalse(s.siriRead, "Siri is told nothing until the owner says so")
        XCTAssertFalse(s.siriAnswer, "Siri answers nothing until the owner says so")
    }

    func testSiriMayAnswerOnlyWhereItMayRead() {
        let store = MemoryStore(["siri_answer": "1"])
        XCTAssertFalse(SettingsStore(store, debug: false).load().siriAnswer, "answering without reading is not a state")
        var s = Settings()
        s.siriAnswer = true
        SettingsStore(store, debug: false).save(s)
        XCTAssertEqual(store.string("siri_answer"), "0")
        s.siriRead = true
        SettingsStore(store, debug: false).save(s)
        let back = SettingsStore(store, debug: false).load()
        XCTAssertTrue(back.siriRead && back.siriAnswer)
    }

    func testRemovingAHubTellsWhoeverShowsItsPanesOutsideTheApp() async {
        let (model, _, _) = make()
        await model.listAll()
        XCTAssertFalse(Board.parse(model.boardJson()).rows.isEmpty)
        var told = 0
        model.onListed = { told += 1 }
        model.removeHub(model.conns[0].id)
        XCTAssertEqual(told, 1)
        XCTAssertFalse(model.hasToken)
        XCTAssertTrue(Board.parse(model.boardJson()).rows.isEmpty, "the widget and the watch keep nothing of a hub that is gone")
    }

    func testAModelStartedWithoutItsTokensFindsThemWhenItStarts() async {
        // What a launch on a locked phone looks like: the hub is known, its token cannot be read.
        let tokens = MemoryTokens()
        let store = MemoryStore()
        let first = AppModel(tokens: tokens, store: store, debug: false, model: "iPhone", userAgent: "muxway-ios/test", transport: FixtureHub("demo"))
        XCTAssertNil(first.saveHub(id: nil, name: "home", url: FixtureHub.url, token: FixtureHub.token))
        let id = first.conns[0].id
        let locked = MemoryTokens()
        let model = AppModel(tokens: locked, store: store, debug: false, model: "iPhone", userAgent: "muxway-ios/test", transport: FixtureHub("demo"))
        XCTAssertFalse(model.hasToken)
        try? locked.save(hub: id, token: FixtureHub.token)
        model.start()
        XCTAssertTrue(model.hasToken)
        model.stop()
    }

    // MARK: Siri and Shortcuts

    private func siri(_ model: AppModel, read: Bool, answer: Bool) {
        var s = model.settings
        s.siriRead = read
        s.siriAnswer = answer
        model.saveSettings(s)
    }

    func testWithSiriOffNothingIsToldAndNothingIsAsked() async {
        let (model, hub, _) = make()
        let before = hub.seen.count
        let saved = Board(rows: [Row(address: "x", name: "deploy", state: Board.waiting, kind: "question", at: 1, text: "")], at: 1, live: true)
        let asked = await model.askedBoard(saved: saved)
        XCTAssertEqual(asked.board, Board.empty, "not even the saved board")
        XCTAssertFalse(asked.fresh)
        XCTAssertEqual(hub.seen.count, before, "no request for a question nobody may ask")
        XCTAssertEqual(model.voiceRefusal(), Asked.off)
        let said = await model.answerByVoice(key(model, claude), choice: "yes")
        XCTAssertEqual(said, Asked.off)
        XCTAssertFalse(hub.seen.contains { $0.hasSuffix("/answer") })
    }

    func testAVoiceAnswerNeedsItsOwnSwitch() async {
        let (model, hub, _) = make()
        siri(model, read: true, answer: false)
        await model.listAll()
        XCTAssertEqual(model.voiceRefusal(), Asked.answerOff)
        let said = await model.answerByVoice(key(model, claude), choice: "yes")
        XCTAssertEqual(said, Asked.answerOff)
        XCTAssertFalse(hub.seen.contains { $0.hasSuffix("/answer") })
    }

    func testAVoiceAnswerPassesTheOutsideCheck() async {
        let (model, hub, _) = make()
        siri(model, read: true, answer: true)
        XCTAssertNil(model.voiceRefusal())
        let unlisted = await model.answerByVoice(Keys.make(model.conns[0].id, "alice-laptop/gone/1.0"), choice: "yes")
        XCTAssertEqual(unlisted, "Nothing waits there any more")
        let readOnlySaid = await model.answerByVoice(key(model, readOnly), choice: "yes")
        XCTAssertEqual(readOnlySaid, "Read only")
        let notOffered = await model.answerByVoice(key(model, claude), choice: "maybe")
        XCTAssertEqual(notOffered, "Nothing waits there any more")
        let odd = await model.answerByVoice("not a key", choice: "yes")
        XCTAssertEqual(odd, "Nothing waits there any more")
        XCTAssertFalse(hub.seen.contains { $0.hasSuffix("/answer") }, "nothing reached the hub so far")
        let said = await model.answerByVoice(key(model, claude), choice: "yes")
        XCTAssertEqual(said, "Answered yes")
        XCTAssertEqual(hub.seen.filter { $0.hasSuffix("/answer") }.count, 1)
        // The same again: the question is gone, and the fresh listing says so before any request.
        let again = await model.answerByVoice(key(model, claude), choice: "yes")
        XCTAssertEqual(again, "Nothing waits there any more")
        XCTAssertEqual(hub.seen.filter { $0.hasSuffix("/answer") }.count, 1)
    }

    func testVoiceAnswersAreLimited() {
        var at = Date(timeIntervalSince1970: 1_767_225_600)
        let model = AppModel(tokens: MemoryTokens(), store: MemoryStore(), debug: false, model: "iPhone", userAgent: "muxway-ios/test",
                             transport: FixtureHub("demo"), clock: { at })
        siri(model, read: true, answer: true)
        XCTAssertNil(model.voiceRefusal())
        XCTAssertEqual(model.voiceRefusal(), Asked.tooFast, "two inside a second")
        for _ in 0..<9 {
            at += 2
            XCTAssertNil(model.voiceRefusal())
        }
        at += 2
        XCTAssertEqual(model.voiceRefusal(), Asked.tooFast, "the eleventh of a minute")
        at += 60
        XCTAssertNil(model.voiceRefusal())
    }

    func testAVoiceQuestionGetsAFreshBoardOrTheSavedOne() async {
        let (model, hub, _) = make()
        siri(model, read: true, answer: false)
        let saved = Board(rows: [Row(address: "x", name: "old", state: Board.quiet, kind: "", at: 0, text: "")], at: 1, live: true)
        let asked = await model.askedBoard(saved: saved)
        XCTAssertTrue(asked.fresh)
        XCTAssertEqual(asked.board.rows.count, 7)
        XCTAssertEqual(asked.board.waiting, 2)
        XCTAssertTrue(hub.seen.contains { $0.hasSuffix("/v1/panes") })
        XCTAssertTrue(asked.board.rows.allSatisfy { $0.text.isEmpty }, "no notice text without the owner's setting")
        // No hub answers (a locked phone reads no token, so it has no connection at all).
        let alone = AppModel(tokens: MemoryTokens(), store: MemoryStore(), debug: false, model: "iPhone", userAgent: "muxway-ios/test", transport: FixtureHub("demo"))
        siri(alone, read: true, answer: false)
        let fallback = await alone.askedBoard(saved: saved)
        XCTAssertFalse(fallback.fresh)
        XCTAssertEqual(fallback.board, saved)
    }

    func testAHubThatRefusesTheTokenLeavesTheSavedBoard() async {
        let (model, _, _) = make(token: "mxt_" + String(repeating: "Z", count: 43))
        siri(model, read: true, answer: false)
        let saved = Board(rows: [], at: 1, live: true)
        let asked = await model.askedBoard(saved: saved)
        XCTAssertFalse(asked.fresh)
        XCTAssertEqual(asked.board, saved)
    }

    func testDirectTypingSendsEveryPressInOrder() async {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, shell)
        model.openPane(k)
        await wait("the first frame") { model.state(k).read }
        // Faster than the hub answers: the presses after the first wait, and leave together.
        for c in ["e", "c", "h", "o", " ", "h", "i"] { XCTAssertTrue(model.direct(k, .text(c))) }
        XCTAssertTrue(model.direct(k, .text("\n")))
        await wait("the queue to empty") { model.queuedCount(k) == 0 && !model.state(k).busy }
        XCTAssertTrue(model.state(k).content.contains("echo hi\n$ "), model.state(k).content)
        let inputs = hub.seen.filter { $0 == "POST /v1/panes/alice-laptop/work/1.1/input" }.count
        XCTAssertLessThan(inputs, 8, "presses waiting together leave as one request")
    }

    func testDirectTypingSendsNoControlCharacterAndNoKeyOutsideTheGrammar() async {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, shell)
        XCTAssertFalse(model.direct(k, .text("\u{1b}")))
        XCTAssertFalse(model.direct(k, .text("\u{07}")))
        XCTAssertFalse(model.direct(k, .key("\u{1b}[A")))
        XCTAssertFalse(model.direct(k, .key("Enter; rm")))
        XCTAssertFalse(hub.seen.contains { $0.hasPrefix("POST") })
        XCTAssertTrue(model.direct(k, .key("BSpace")))
        await wait("the key") { hub.seen.contains("POST /v1/panes/alice-laptop/work/1.1/input") }
    }

    func testDirectTypingIntoAReadOnlyPaneSendsNothing() async {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, readOnly)
        XCTAssertFalse(model.direct(k, .text("x")))
        XCTAssertFalse(model.direct(k, .key("Enter")))
        XCTAssertEqual(model.queuedCount(k), 0)
        XCTAssertFalse(hub.seen.contains { $0.hasPrefix("POST") })
    }

    func testDirectTypingKeepsAtMostTheCapWaiting() async {
        let (model, _, _) = make()
        await model.listAll()
        let k = key(model, shell)
        model.state(k).busy = true
        for _ in 0..<AppModel.maxQueued { XCTAssertTrue(model.direct(k, .text("x"))) }
        XCTAssertFalse(model.direct(k, .text("x")))
        XCTAssertEqual(model.queuedCount(k), AppModel.maxQueued)
        XCTAssertNotNil(model.sendError)
    }

    func testAFileGoesToTheInboxAndItsPathOntoTheLine() async {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, shell)
        model.line = "look at"
        let ok = await model.sendFile(k, data: Data([0x89, 0x50, 0x4e, 0x47]), name: "shot.PNG", mime: "image/png")
        XCTAssertTrue(ok)
        XCTAssertEqual(model.line, "look at ~/.muxway/inbox/20261208-120000-fixture.png ")
        XCTAssertNil(model.fileGoing)
        XCTAssertTrue(hub.seen.contains("POST /v1/panes/alice-laptop/work/1.1/files"))
    }

    func testAFileTooLargeEmptyOrForAReadOnlyPaneNeverLeaves() async {
        let (model, hub, _) = make()
        await model.listAll()
        let big = await model.sendFile(key(model, shell), data: Data(count: Files.maxBytes + 1), name: "big.zip", mime: nil)
        XCTAssertFalse(big)
        XCTAssertNotNil(model.sendError)
        let ro = await model.sendFile(key(model, readOnly), data: Data([1]), name: "a.txt", mime: nil)
        XCTAssertFalse(ro)
        let empty = await model.sendFile(key(model, shell), data: Data(), name: "a.txt", mime: nil)
        XCTAssertFalse(empty)
        XCTAssertFalse(hub.seen.contains { $0.hasSuffix("/files") })
        XCTAssertEqual(model.line, "")
    }

    func testAFileOverTheCapIsRefusedWithItsSizeSaid() {
        XCTAssertEqual(Files.tooLarge(41 << 20), "too large: 41.0 MiB of 8.0 MiB")
        XCTAssertFalse(Files.fits(Int64(Files.maxBytes) + 1))
        // A picked photo or video travels under its type's extension alone.
        XCTAssertEqual(Files.type(nil, name: "photo.jpg"), "image/jpeg")
        XCTAssertEqual(Files.type(nil, name: "photo.mov"), Files.octet)
        XCTAssertEqual(Files.ext("photo.mov"), "mov")
        XCTAssertNil(Files.ext("photo.a-b"))
    }

    // MARK: the microphone

    /// A model whose clock the test moves, so the five seconds between clips are the test's.
    private func heard() async -> (AppModel, FixtureHub, () -> Void) {
        let hub = FixtureHub("demo")
        final class Now: @unchecked Sendable { var at = Date(timeIntervalSince1970: 1_800_000_000) }
        let now = Now()
        let model = AppModel(tokens: MemoryTokens(), store: MemoryStore(), debug: false, model: "iPhone", userAgent: "muxway-ios/test",
                             transport: hub, clock: { now.at })
        XCTAssertNil(model.saveHub(id: nil, name: "home", url: FixtureHub.url, token: FixtureHub.token))
        await model.listAll()
        return (model, hub, { now.at = now.at.addingTimeInterval(6) })
    }

    private func clip(_ seconds: Double) -> Data { Clip.wav(Data(count: Int(seconds * Double(Clip.sampleRate)) * 2)) }

    func testAClipsWordsLandOnTheLineAfterASpaceAndNothingIsSent() async {
        let (model, hub, _) = await heard()
        let k = key(model, shell)
        XCTAssertTrue(model.hears(k))
        model.line = "then"
        let ok = await model.hear(k, wav: clip(1))
        XCTAssertTrue(ok)
        XCTAssertEqual(model.line, "then " + FixtureHub.heard)
        XCTAssertFalse(model.hearing)
        XCTAssertEqual(hub.clips, [44 + Clip.sampleRate * 2])
        // Heard is not typed: no input reached any pane.
        XCTAssertFalse(hub.seen.contains { $0.hasSuffix("/input") })
        XCTAssertNil(model.sendError)
    }

    func testAClipTooShortOrTooSoonNeverLeaves() async {
        let (model, hub, later) = await heard()
        let k = key(model, shell)
        let short = await model.hear(k, wav: clip(0.4))
        XCTAssertFalse(short)
        XCTAssertEqual(model.sendError, Clip.tooShort)
        XCTAssertTrue(hub.clips.isEmpty)
        let first = await model.hear(k, wav: clip(1))
        XCTAssertTrue(first)
        model.sendError = nil
        let soon = await model.hear(k, wav: clip(1))
        XCTAssertFalse(soon)
        XCTAssertEqual(model.sendError, Clip.tooFast)
        XCTAssertEqual(hub.clips.count, 1)
        // The hub's own limit, when the phone's clock is ahead of it: said in the same words.
        later()
        model.sendError = nil
        let refused = await model.hear(k, wav: clip(1))
        XCTAssertFalse(refused)
        XCTAssertEqual(model.sendError, Clip.tooFast)
        XCTAssertEqual(model.line, FixtureHub.heard)
    }

    func testNoMicrophoneForAReadOnlyPaneOrAHubWithoutATranscriber() async {
        let (model, hub, _) = await heard()
        XCTAssertFalse(model.hears(key(model, readOnly)))
        let ro = await model.hear(key(model, readOnly), wav: clip(1))
        XCTAssertFalse(ro)
        XCTAssertFalse(hub.seen.contains("POST /v1/transcribe"))
        // The hub is asked once whether it has one, however often it is listed.
        await model.listAll()
        XCTAssertEqual(hub.seen.filter { $0 == "GET /v1/transcribe" }.count, 1)
        let (bare, none, _) = make("empty")
        await bare.listAll()
        XCTAssertFalse(bare.conns[0].transcriber)
        XCTAssertFalse(none.seen.contains("POST /v1/transcribe"))
    }

    func testTheHubsRefusalsAreSaidInTheGuidelinesWords() {
        XCTAssertEqual(Clip.refusal("bad_input"), "too short")
        XCTAssertEqual(Clip.refusal("rate_limited"), "one clip every five seconds")
        for code in ["not_found", "provider_unavailable", "too_large", "internal", ""] { XCTAssertEqual(Clip.refusal(code), "transcriber unavailable", code) }
        XCTAssertEqual(Clip.onLine("", words: "run it"), "run it")
        XCTAssertEqual(Clip.onLine("then ", words: "run it"), "then run it")
        XCTAssertEqual(Clip.onLine("then", words: "run it"), "then run it")
        XCTAssertTrue(Clip.longEnough(clip(0.5)))
        XCTAssertFalse(Clip.longEnough(clip(0.49)))
        XCTAssertFalse(Clip.longEnough(Data()))
        XCTAssertEqual(Clip.status([0, 1], seconds: 4.9), "● ▁▁▁▁▁▁▁█ 4 s")
    }

    // MARK: the bars

    func testTheSectionBarIsAwayWhileThePaneViewHasTheScreen() async {
        let (model, _, _) = make()
        await model.listAll()
        // The list in front: shown in either width.
        XCTAssertTrue(model.sectionBarShown(regular: false))
        XCTAssertTrue(model.sectionBarShown(regular: true))
        model.openPane(key(model, shell))
        // Compact width: the pane view is the screen.
        XCTAssertFalse(model.sectionBarShown(regular: false))
        // Regular width: the list stands beside the pane, and the bar with it, until full screen.
        XCTAssertTrue(model.sectionBarShown(regular: true))
        model.toggleFullScreen()
        XCTAssertFalse(model.sectionBarShown(regular: true))
        model.showList()
        XCTAssertTrue(model.sectionBarShown(regular: true))
        // Back to the list, and in every other section, whatever is open behind.
        model.back()
        XCTAssertTrue(model.sectionBarShown(regular: false))
        model.openPane(key(model, shell))
        for s in [AppSection.inbox, .mail, .settings] {
            model.section = s
            XCTAssertTrue(model.sectionBarShown(regular: false))
            XCTAssertTrue(model.sectionBarShown(regular: true))
        }
    }

    // MARK: a shell Claude has left

    func testAPaneWhoseProgramBecameAShellGetsTheShellsRowAtTheNextListing() async throws {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, claude)
        let before = try XCTUnwrap(model.pane(k))
        XCTAssertEqual(Commands.forPane(before, recent: [])?.kind, Commands.Kind.claude)
        // Claude exits: the command is the shell's again, the title still begins with the spark.
        hub.setCommand(claude, "bash")
        await model.listAll()
        let after = try XCTUnwrap(model.pane(k))
        XCTAssertTrue(after.title.hasPrefix(Lens.mark))
        XCTAssertNil(Lens.agent(after))
        XCTAssertEqual(Commands.forPane(after, recent: [])?.kind, Commands.Kind.shell)
        XCTAssertEqual(Lens.describe(after).name, "bash")
    }

    // MARK: the wheel

    /// The shell pane, opened, its program said to have the mouse.
    private func mousePane() async -> (AppModel, FixtureHub, String) {
        let (model, hub, _) = make()
        hub.setMouse(shell, true)
        await model.listAll()
        let k = key(model, shell)
        model.openPane(k)
        await wait("the first frame") { model.state(k).read }
        await wait("the read done") { !model.state(k).busy }
        return (model, hub, k)
    }

    func testADragsNotchesGoGatheredInRequestsOfFiftyAtMost() async {
        let (model, hub, k) = await mousePane()
        // A fast drag: three moves before the first request leaves.
        model.wheel(k, up: true, x: 5, y: 3, count: 30)
        model.wheel(k, up: true, x: 6, y: 4, count: 30)
        model.wheel(k, up: true, x: 7, y: 5, count: 30)
        await wait("the wheel") { hub.mouse.count == 2 && !model.state(k).busy }
        XCTAssertEqual(hub.mouse, ["wheelup 6,4 50", "wheelup 7,5 40"], "each request at the cell its last notch was turned at")
        // Then the other way, at the cell under the finger.
        model.wheel(k, up: false, x: 2, y: 9, count: 3)
        await wait("the wheel down") { hub.mouse.count == 3 && !model.state(k).busy }
        XCTAssertEqual(hub.mouse.last, "wheeldown 2,9 3")
        XCTAssertNil(model.sendError)
    }

    func testAHugeDragIsCappedAndNothingAboveFiftyLeaves() async {
        let (model, hub, k) = await mousePane()
        model.wheel(k, up: false, x: 1, y: 1, count: 10_000)
        await wait("the wheel") { !hub.mouse.isEmpty && !model.state(k).busy && model.state(k).wheelTask == nil }
        let counts = hub.mouse.compactMap { Int($0.split(separator: " ").last ?? "") }
        XCTAssertTrue(counts.allSatisfy { (1...50).contains($0) }, "\(hub.mouse)")
        XCTAssertLessThanOrEqual(counts.reduce(0, +), 200, "the queue keeps four entries at most")
    }

    func testAnOlderHubGetsTheNotchesOneByOneFromThenOn() async {
        let (model, hub, k) = await mousePane()
        hub.refuseWheelCounts()
        model.wheel(k, up: true, x: 5, y: 3, count: 3)
        await wait("the wheel") { hub.mouse.count == 3 && !model.state(k).busy }
        let inputs = hub.seen.filter { $0 == "POST /v1/panes/alice-laptop/work/1.1/input" }.count
        model.wheel(k, up: true, x: 5, y: 3, count: 2)
        await wait("the wheel again") { hub.mouse.count == 5 && !model.state(k).busy }
        XCTAssertEqual(hub.mouse, Array(repeating: "wheelup 5,3 1", count: 5))
        // The counted request is not tried again: two notches, two requests.
        XCTAssertEqual(hub.seen.filter { $0 == "POST /v1/panes/alice-laptop/work/1.1/input" }.count, inputs + 2)
        XCTAssertNil(model.sendError)
    }

    func testAPaneWithoutTheMouseGetsNoWheel() async {
        let (model, hub, _) = make()
        await model.listAll()
        let k = key(model, shell)
        model.openPane(k)
        await wait("the first frame") { model.state(k).read }
        let before = hub.seen.filter { $0.hasPrefix("POST") }.count
        model.wheel(k, up: true, x: 5, y: 3, count: 4)
        model.wheel(k, up: true, x: 0, y: 3, count: 4)
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(hub.seen.filter { $0.hasPrefix("POST") }.count, before)
        XCTAssertTrue(hub.mouse.isEmpty)
    }

    func testAWheelOutsideThePaneOrOfNoNotchNeverLeaves() async {
        let (model, hub, k) = await mousePane()
        model.wheel(k, up: true, x: 0, y: 3, count: 4)
        model.wheel(k, up: true, x: 5, y: 0, count: 4)
        model.wheel(k, up: true, x: 5, y: 3, count: 0)
        model.wheel(k, up: true, x: 5, y: 3, count: -3)
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(hub.mouse.isEmpty)
    }
}
