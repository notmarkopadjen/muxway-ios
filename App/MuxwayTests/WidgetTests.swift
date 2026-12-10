import MuxwayClient
import MuxwayProtocol
import SwiftUI
import XCTest
@testable import Muxway

/// The iPhone's widget: what it is given (the saved board, never a token), when it says
/// *stale*, where a tap goes, and how it is drawn in the three themes. The drawings are kept as
/// the run's screenshots (`widget-…`); the content is synthetic.
@MainActor
final class WidgetTests: XCTestCase {
    private let now: Int64 = 1_767_225_600
    private var date: Date { Date(timeIntervalSince1970: TimeInterval(now)) }

    private func row(_ n: Int, _ name: String, _ state: Int = Board.quiet, kind: String = "", text: String = "", mail: Int = 0, later: Bool = false) -> Row {
        Row(address: "h1:alice-laptop/work/1.\(n)", name: name, state: state, kind: kind, at: now - Int64(60 * n), text: text, mail: mail, later: later)
    }

    private var waiting: Board {
        Board(rows: [row(0, "deploy", Board.waiting, kind: "question", text: "ship to staging?"), row(1, "shop", Board.waiting, kind: "done"),
                     row(2, "notes", Board.working, mail: 2), row(3, "build"), row(4, "logs", later: true), row(5, "scratch")], at: now, live: true)
    }

    private var quiet: Board { Board(rows: [row(0, "deploy"), row(1, "shop")], at: now, live: true) }

    // MARK: the timeline

    func testACurrentBoardGetsASecondEntryAtTheMomentItGoesStale() {
        let entries = BoardEntry.entries(waiting, connected: true, from: date)
        XCTAssertEqual(entries.count, 2)
        XCTAssertNil(entries[0].problem)
        XCTAssertEqual(entries[0].summary, "?2")
        XCTAssertEqual(entries[1].problem, Glance.stale)
        XCTAssertEqual(entries[1].date, Date(timeIntervalSince1970: TimeInterval(now + Board.staleSeconds + 1)))
        XCTAssertEqual(entries[1].summary, "–", "an old count is never shown as current")
    }

    func testABoardWithAProblemHasOneEntryThatSaysIt() {
        let old = Board(rows: waiting.rows, at: now - 3_600, live: true)
        XCTAssertEqual(BoardEntry.entries(old, connected: true, from: date).map(\.problem), [Glance.stale])
        XCTAssertEqual(BoardEntry.entries(Board.empty, connected: true, from: date).map(\.problem), [Glance.noBoard])
        XCTAssertEqual(BoardEntry.entries(waiting, connected: false, from: date).map(\.problem), [Glance.noHub])
    }

    // MARK: where a tap goes

    func testATapOpensThePaneThatWaitedLongestThroughTheAppsOwnLinkCheck() async throws {
        let model = AppModel(tokens: MemoryTokens(), store: MemoryStore(), debug: true, model: "iPhone", userAgent: "muxway-ios/test", transport: FixtureHub("demo"))
        XCTAssertNil(model.saveHub(id: nil, name: "home", url: FixtureHub.url, token: FixtureHub.token))
        await model.listAll()
        let board = Board.parse(model.boardJson())
        let entry = BoardEntry.entries(board, connected: true, from: Date())[0]
        let url = try XCTUnwrap(BoardWidgetView.target(entry))
        XCTAssertEqual(url.scheme, "muxway")
        XCTAssertNil(model.openLink(url.absoluteString))
        XCTAssertEqual(model.view.focused, board.rows[0].address, "the widget's link opened its pane")
        XCTAssertFalse(url.absoluteString.contains(FixtureHub.token))
    }

    func testNoLinkIsMadeForAKeyOutsideTheGrammarAndAProblemOpensOnlyTheApp() {
        for odd in ["", "not a key", "a/b/1.0&pane=other", "alice-laptop/work/1.0\u{1b}", String(repeating: "x", count: 4_000)] {
            XCTAssertNil(WidgetLink.pane(odd), odd)
        }
        let stale = BoardEntry(date: date, board: waiting, problem: Glance.stale)
        XCTAssertEqual(BoardWidgetView.target(stale), WidgetLink.app)
        XCTAssertEqual(BoardWidgetView.target(BoardEntry(date: date, board: quiet, problem: nil)), WidgetLink.app)
    }

    // MARK: what is saved for the widget

    func testTheSavedBoardHoldsNoTokenAndIsClearedWithTheLastHub() async throws {
        let secret = "mxt_" + String(repeating: "W", count: 43)
        let model = AppModel(tokens: MemoryTokens(), store: MemoryStore(), debug: true, model: "iPhone", userAgent: "muxway-ios/test", transport: FixtureHub("demo"))
        XCTAssertNil(model.saveHub(id: nil, name: "home", url: FixtureHub.url, token: FixtureHub.token))
        let group = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "MuxwayAppGroup") as? String)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: group))
        let kept = (defaults.string(forKey: "board"), defaults.object(forKey: "connected"), defaults.string(forKey: "theme"))
        defer {
            defaults.set(kept.0, forKey: "board")
            defaults.set(kept.1, forKey: "connected")
            defaults.set(kept.2, forKey: "theme")
        }
        let bridge = WidgetBridge(model: model)
        await model.listAll()
        bridge.listed()
        XCTAssertTrue(BoardStore.connected)
        XCTAssertEqual(BoardStore.load().rows.count, 7)
        for (key, value) in defaults.dictionaryRepresentation() where ["board", "connected", "theme"].contains(key) {
            let text = String(describing: value)
            XCTAssertFalse(text.contains(FixtureHub.token) || text.contains(secret), "\(key) holds a token")
            XCTAssertFalse(text.contains(FixtureHub.url), "\(key) holds a hub's address")
        }
        model.removeHub(model.conns[0].id)
        bridge.listed()
        XCTAssertFalse(BoardStore.connected)
        XCTAssertTrue(BoardStore.load().rows.isEmpty, "nothing of a removed hub's panes stays for a Lock Screen")
        XCTAssertEqual(BoardStore.problem(BoardStore.load(), now: now), Glance.noHub)
    }

    // MARK: how it is drawn

    private func draw(_ name: String, _ entry: BoardEntry, medium: Bool, theme: String) throws {
        let t = Theme.named(theme)
        let size = medium ? CGSize(width: 364, height: 170) : CGSize(width: 170, height: 170)
        let view = BoardWidgetView(entry: entry, medium: medium, theme: t)
            .padding(16)
            .frame(width: size.width, height: size.height)
            .background(t.bg)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.uiImage, name)
        XCTAssertEqual(image.size.width, size.width, accuracy: 1, name)
        XCTAssertEqual(image.size.height, size.height, accuracy: 1, name)
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["MUXWAY_SHOTS"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? image.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    func testTheWidgetIsDrawnInEveryThemeAndState() throws {
        let states: [(String, BoardEntry)] = [
            ("waiting", BoardEntry(date: date, board: waiting, problem: nil)),
            ("quiet", BoardEntry(date: date, board: quiet, problem: nil)),
            ("stale", BoardEntry(date: date, board: waiting, problem: Glance.stale)),
            ("nohub", BoardEntry(date: date, board: Board.empty, problem: Glance.noHub)),
        ]
        for theme in ThemeTokens.all.map(\.name) {
            for (state, entry) in states {
                try draw("widget-small-\(theme)-\(state)", entry, medium: false, theme: theme)
                try draw("widget-medium-\(theme)-\(state)", entry, medium: true, theme: theme)
            }
        }
    }
}
