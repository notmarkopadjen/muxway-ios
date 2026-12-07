import Foundation
import MuxwayProtocol
import Observation
import WatchConnectivity
import WidgetKit

/// The watch's side. It holds no token and reaches no network: it asks the iPhone app, which
/// lists, ranks, reads and writes for it, and draws the answers. Every message in either
/// direction is read defensively.
@MainActor @Observable
final class WatchModel: NSObject, WCSessionDelegate {
    var board = BoardStore.load()
    var theme = BoardStore.theme
    /// `no phone` while the iPhone cannot be reached.
    var reachable = false
    var asking = false
    /// The tail of the pane on screen.
    var tail: Wire.Tail?
    var tailError = ""
    /// The last write's outcome, in words.
    var said = ""

    @ObservationIgnored private var session: WCSession? { WCSession.isSupported() ? WCSession.default : nil }
    @ObservationIgnored private var counter = 0

    /// `-fixture demo` (a debug build only): a synthetic board and tail, and no link at all, for
    /// screenshots and UI tests on a simulator that has no phone.
    @ObservationIgnored private var fixture = false

    // The fixture's board and tail are in a debug build only.
    #if DEBUG
    private func startFixture() {
        fixture = true
        reachable = true
        let now = self.now
        board = Board(rows: [
            Row(address: "alice-laptop/work/1.0", name: "add an index", state: Board.waiting, kind: "question", at: now - 120, text: "", choices: ["yes", "no", "always"]),
            Row(address: "build-box/ci/1.1", name: "Gemini", state: Board.waiting, kind: "idle", at: now - 540, text: ""),
            Row(address: "alice-laptop/work/1.2", name: "refactor the api", state: Board.working, kind: "", at: 0, text: ""),
            Row(address: "alice-laptop/work/1.1", name: "zsh", state: Board.quiet, kind: "", at: 0, text: "", mail: 2),
            Row(address: "build-box/logs/1.0", name: "tail", state: Board.quiet, kind: "", at: 0, text: "", later: true),
        ], at: now, live: true)
    }

    private func fixtureTail(_ address: String) -> Wire.Tail {
        let e = "\u{1b}"
        return Wire.Tail(id: "f", address: address, etag: "f", lines: [
            "> add an index on users.email", "",
            "\(e)[32m●\(e)[0m Read db/schema.sql",
            "\(e)[32m●\(e)[0m Write db/migrate/0007_idx.sql",
            "\(e)[2m  + CREATE INDEX idx_users_email\(e)[0m",
            "\(e)[32m●\(e)[0m Bash(make migrate-dry)", "",
            "Run the migration?", "$ make migrate", "1. yes   2. no   3. always",
        ], writable: true, transcriber: false, command: "claude")
    }
    #endif

    func start() {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "fixture") == "demo" { startFixture(); return }
        #endif
        guard let session else { return }
        session.delegate = self
        session.activate()
    }

    var now: Int64 { Int64(Date().timeIntervalSince1970) }

    /// What is wrong, for the list's first line; nil when the board is current.
    var problem: String? {
        if !reachable && BoardStore.problem(board, now: now) != nil { return "no phone" }
        return BoardStore.problem(board, now: now)
    }

    private func nextId() -> String {
        counter += 1
        return "w\(Int(Date().timeIntervalSince1970))-\(counter)"
    }

    private func take(board json: String, theme name: String?) {
        guard json.utf8.count <= Wire.maxBytes else { return }
        BoardStore.save(json, theme: name)
        board = Board.parse(json)
        theme = BoardStore.theme
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Asks the phone for the board. A message from the watch wakes the iPhone app.
    func ask() {
        if fixture { return }
        guard let session, session.isReachable else { reachable = false; return }
        asking = true
        session.sendMessage(["path": "/board"], replyHandler: { reply in
            let json = reply["board"] as? String
            let theme = reply["theme"] as? String
            Task { @MainActor in
                self.asking = false
                if let json { self.take(board: json, theme: theme) }
            }
        }, errorHandler: { _ in
            Task { @MainActor in self.asking = false; self.reachable = false }
        })
    }

    private func send(_ path: String, _ body: Data, reply: @escaping (String, Data) -> Void) {
        #if DEBUG
        if fixture {
            // The fixture answers every read with its tail and every write with "done".
            if path == Wire.read, let r = Wire.request(path, bytes: body) {
                reply(Wire.tail, Wire.tail(fixtureTail(r.address)))
            } else {
                reply(Wire.done, Wire.done(Wire.Done(id: Wire.request(path, bytes: body)?.id ?? "", ok: true)))
            }
            return
        }
        #endif
        guard let session, session.isReachable else {
            reachable = false
            reply("", Data())
            return
        }
        session.sendMessage(["path": path, "body": body], replyHandler: { answer in
            let path = answer["path"] as? String ?? ""
            let body = answer["body"] as? Data ?? Data()
            Task { @MainActor in reply(path, body.count <= Wire.maxBytes ? body : Data()) }
        }, errorHandler: { _ in
            Task { @MainActor in self.reachable = false; reply("", Data()) }
        })
    }

    /// The pane's tail, through the phone.
    func read(_ address: String) {
        let etag = tail?.address == address ? tail?.etag ?? "" : ""
        if tail?.address != address { tail = nil; tailError = "" }
        send(Wire.read, Wire.read(nextId(), address: address, etag: etag)) { path, body in
            guard path == Wire.tail, let t = Wire.tail(body), t.address == address else {
                if self.tail == nil { self.tailError = self.reachable ? "no answer" : "no phone" }
                return
            }
            if !t.error.isEmpty { self.tailError = WatchModel.words(t.error); return }
            self.tailError = ""
            // Unchanged content comes back without lines: the ones held stay.
            var next = t
            if next.lines == nil { next.lines = self.tail?.lines }
            self.tail = next
        }
    }

    private func write(_ path: String, _ body: Data, _ address: String) {
        said = "…"
        send(path, body) { path, body in
            guard path == Wire.done, let d = Wire.done(body) else { self.said = self.reachable ? "no answer" : "no phone"; return }
            self.said = d.ok ? "sent" : WatchModel.words(d.error)
            if d.ok { self.read(address); self.ask() }
        }
    }

    func key(_ address: String, _ name: String) { write(Wire.key, Wire.key(nextId(), address: address, key: name), address) }
    func text(_ address: String, _ text: String, enter: Bool = true) { write(Wire.text, Wire.text(nextId(), address: address, text: text, enter: enter), address) }
    func answer(_ address: String, _ choice: String) { write(Wire.answer, Wire.answer(nextId(), address: address, choice: choice), address) }
    func later(_ address: String, on: Bool) { write(Wire.later, Wire.later(nextId(), address: address, on: on), address) }

    /// Hands the pane to the iPhone: the app there opens it.
    func openOnPhone(_ address: String) {
        if fixture { said = "on the phone"; return }
        guard let session, session.isReachable else { reachable = false; said = "no phone"; return }
        session.sendMessage(["path": "/open", "address": address], replyHandler: { _ in
            Task { @MainActor in self.said = "on the phone" }
        }, errorHandler: { _ in
            Task { @MainActor in self.said = "no phone" }
        })
    }

    /// The gate's words, for a person.
    static func words(_ code: String) -> String {
        switch code {
        case "not_allowed": return "the phone does not let the watch answer"
        case "read_only": return "read only"
        case "no_question": return "nothing waits there any more"
        case "rate_limited": return "too fast, wait a moment"
        case "paused": return "the phone is paused"
        case "no_connection": return "no connection"
        case "refused": return "refused"
        default: return code.isEmpty ? "refused" : code
        }
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let reachable = session.isReachable
        let context = session.receivedApplicationContext
        let json = context["board"] as? String
        let theme = context["theme"] as? String
        Task { @MainActor in
            self.reachable = reachable
            if let json { self.take(board: json, theme: theme) }
            self.ask()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.reachable = reachable
            if reachable { self.ask() }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let json = context["board"] as? String
        let theme = context["theme"] as? String
        Task { @MainActor in if let json { self.take(board: json, theme: theme) } }
    }
}
