import Foundation
import MuxwayProtocol

// A debug build only (SwiftPM and Xcode both define DEBUG there): a release build of the app
// holds no fixture hub and none of its made-up panes. The packages' tests are built for debug.
#if DEBUG
/// A hub that is not one: synthetic hosts and panes answered from memory, in the protocol's own
/// JSON, through the same `Transport` a real hub is reached by. It is what screenshots are taken
/// of and what the UI tests run against when no throwaway hub is in reach. Everything in it is
/// made up; it opens no connection and reads nothing of the machine it runs on.
public final class FixtureHub: Transport, @unchecked Sendable {
    public static let url = "https://hub.example.com"
    /// The only token the fixture takes; any other is refused, as a hub refuses one.
    public static let token = "fixture-token"

    private let lock = NSLock()
    private var panes: [[String: Any]] = []
    private var hosts: [[String: Any]] = []
    private var content: [String: String] = [:]
    private var talk: [[String: Any]] = []
    private var events: [[String: Any]] = []
    private var seq: Int64 = 0
    private var requests: [String] = []
    private let start = Int64(Date().timeIntervalSince1970)

    private var mice: [String] = []
    private var countless = false

    /// Every request seen, as `METHOD /path`, for tests.
    public var seen: [String] { lock.withLock { requests } }

    /// Every mouse input taken, as `button x,y count`, for tests.
    public var mouse: [String] { lock.withLock { mice } }

    /// Says the pane's program asked for the mouse, or no longer does, as a listing would.
    public func setMouse(_ address: String, _ on: Bool) {
        lock.withLock { if let i = index(address) { panes[i]["mouse"] = on } }
    }

    /// The pane's program exits, as `exit` in its shell: the pane leaves the listing and the host
    /// renumbers the panes after it in its window, so each of them answers at the address before its own.
    public func exit(_ address: String) { lock.withLock { leave(address) } }

    private func leave(_ address: String) {
        do {
            guard let i = index(address) else { return }
            let gone = panes.remove(at: i)
            content[address] = nil
            let after = panes.indices.filter { j in
                ["host", "session"].allSatisfy { panes[j][$0] as? String == gone[$0] as? String }
                    && panes[j]["window_index"] as? Int == gone["window_index"] as? Int
                    && (panes[j]["pane_index"] as? Int ?? 0) > (gone["pane_index"] as? Int ?? 0)
            }.sorted { (panes[$0]["pane_index"] as? Int ?? 0) < (panes[$1]["pane_index"] as? Int ?? 0) }
            for j in after {
                guard let old = panes[j]["address"] as? String, let n = panes[j]["pane_index"] as? Int,
                      let dot = old.lastIndex(of: ".") else { continue }
                let next = "\(old[...dot])\(n - 1)"
                panes[j]["pane_index"] = n - 1
                panes[j]["address"] = next
                content[next] = content.removeValue(forKey: old)
            }
        }
    }

    /// The pane's program changes, as when Claude exits to the shell that started it: the listing
    /// says the new command, and the title is whatever the old program left there.
    public func setCommand(_ address: String, _ command: String) {
        lock.withLock { if let i = index(address) { panes[i]["command"] = command } }
    }

    /// What the fixture's transcriber hears in every clip.
    public static let heard = "run the tests again"

    /// Every clip taken, by its size in bytes, for tests.
    public var clips: [Int] { lock.withLock { clipSizes } }
    private var clipSizes: [Int] = []
    private var transcriber = false
    private var lastClip: Date?

    /// Answers a wheel `count` as a hub from before the field does: `bad_input`.
    public func refuseWheelCounts() { lock.withLock { countless = true } }

    /// `demo`: two hosts, five open panes in three states, two parked. `empty`: a hub with nothing
    /// marked. `left`: `demo` with its Claude pane a shell again, the title still Claude's.
    public init(_ scenario: String = "demo") {
        if scenario == "empty" { return }
        transcriber = true
        hosts = [
            ["name": "alice-laptop", "online": true, "sessions": true, "close": true, "keys": 2, "ask": true, "rename": true, "later": true, "mail": true],
            ["name": "build-box", "online": true, "keys": 2, "later": true],
        ]
        func pane(_ host: String, _ session: String, _ window: Int, _ index: Int, _ id: Int, _ command: String, title: String = "",
                  cwd: String = "", mode: String = "write", attention: [String: Any]? = nil, later: Bool = false, done: Bool = false,
                  alias: String = "") -> [String: Any] {
            var p: [String: Any] = [
                "host": host, "address": "\(host)/\(session)/\(window).\(index)", "session": session, "window_index": window,
                "window": "main", "pane_index": index, "pane_id": "%\(id)", "width": 80, "height": 24, "title": title.isEmpty ? command : title,
                "command": command, "mode": mode, "alias": alias, "activity": start - 60, "mouse": false, "cursor_x": 3, "cursor_y": 24,
            ]
            if !cwd.isEmpty { p["cwd"] = cwd }
            if let attention { p["attention"] = attention }
            if later { p["later"] = true; p["later_at"] = start - 3600 }
            if done { p["done_at"] = start - 240 }
            return p
        }
        panes = [
            pane("alice-laptop", "work", 1, 0, 1, "claude", title: "✳ add an index", cwd: "/home/alice/src/app",
                 attention: ["kind": "question", "at": start - 120, "text": "Run the migration?", "choices": ["yes", "no", "always"]]),
            pane("alice-laptop", "work", 1, 1, 2, "zsh", cwd: "/home/alice/src/app"),
            pane("alice-laptop", "work", 1, 2, 3, "codex", title: "refactor the api", cwd: "/home/alice/src/api"),
            pane("build-box", "ci", 1, 0, 4, "make", cwd: "/home/alice/src/app", mode: "read"),
            pane("build-box", "ci", 1, 1, 5, "node", title: "gemini", cwd: "/home/alice/src/docs",
                 attention: ["kind": "idle", "at": start - 540, "text": "waiting for input"]),
            pane("build-box", "logs", 1, 0, 6, "tail", later: true),
            pane("alice-laptop", "docs", 1, 0, 7, "opencode", cwd: "/home/alice/src/docs", later: true),
        ]
        let e = "\u{1b}"
        content["alice-laptop/work/1.0"] = [
            "\(e)[2malice@alice-laptop ~/src/app $ claude\(e)[0m",
            "╭──────────────────────────────╮",
            "│ ✳ agent CLI        ~/src/app │",
            "╰──────────────────────────────╯",
            "> add an index on users.email",
            "",
            "\(e)[32m●\(e)[0m Read db/schema.sql",
            "\(e)[32m●\(e)[0m Write db/migrate/0007_idx.sql",
            "\(e)[2m  + CREATE INDEX idx_users_email\(e)[0m",
            "\(e)[2m  +   ON users (email);\(e)[0m",
            "\(e)[32m●\(e)[0m Bash(make migrate-dry)",
            "\(e)[2m  ⎿ 0007_idx ... ok (dry run)\(e)[0m",
            "",
            "┌─ Run the migration? ─────────┐",
            "│ $ make migrate               │",
            "│ 1. yes   2. no   3. always   │",
            "└──────────────────────────────┘",
            "\(e)[7m waiting for an answer \(e)[0m",
        ].joined(separator: "\n")
        content["alice-laptop/work/1.1"] = "$ git status\nOn branch main\nnothing to commit, working tree clean\n$ ls\nMakefile  README.md  db  src\n$ "
        content["alice-laptop/work/1.2"] = "codex\n\(e)[36m▌\(e)[0m refactor the api\n  reading src/api/routes.go\n  \(e)[33mthinking\(e)[0m …"
        content["build-box/ci/1.0"] = "$ make test\ngo test ./...\n\(e)[32mok\(e)[0m  \texample.com/app/db\t0.412s\n\(e)[32mok\(e)[0m  \texample.com/app/api\t1.108s\n$ "
        content["build-box/ci/1.1"] = "gemini\n> summarise docs/protocol\n\nThe protocol has one version, v1.\n\n> "
        content["build-box/logs/1.0"] = "hub.log\nlistening on 192.0.2.10:8443\n"
        content["alice-laptop/docs/1.0"] = "opencode\n> "
        let from: [String: Any] = ["host": "alice-laptop", "address": "alice-laptop/work/1.2", "pane_id": "%3"]
        let to: [String: Any] = ["host": "alice-laptop", "address": "alice-laptop/work/1.0", "pane_id": "%1"]
        // `left`: Claude has exited to the shell that started it and left its title behind.
        if scenario == "left" { panes[0]["command"] = "bash"; panes[0]["attention"] = nil }
        talk = [
            ["seq": 2, "at": start - 300, "actor": ["name": "phone"], "from": from, "to": to, "kind": "mail", "bytes": 44, "text": "the api tests pass again, rebase when you can", "id": 2],
            ["seq": 1, "at": start - 900, "actor": ["name": "phone"], "from": to, "to": from, "kind": "text", "bytes": 31, "text": "which port does the api use?", "id": 1],
        ]
    }

    private func json(_ status: Int, _ object: Any, etag: String? = nil) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        var headers = ["content-type": "application/json"]
        if let etag { headers["etag"] = etag }
        return HTTPResponse(status: status, headers: headers, body: data)
    }

    private func refuse(_ status: Int, _ code: String) -> HTTPResponse { json(status, ["error": code]) }

    private func index(_ address: String) -> Int? { panes.firstIndex { $0["address"] as? String == address } }

    private func etag(_ address: String) -> String {
        let p = index(address).map { panes[$0] } ?? [:]
        var h: UInt64 = 1469598103934665603
        for b in ((content[address] ?? "") + "\(p["width"] ?? 0)x\(p["height"] ?? 0)\(p["alias"] ?? "")").utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return "\"\(String(h, radix: 16))\""
    }

    private func read(_ address: String, _ request: HTTPRequest) -> HTTPResponse {
        guard let i = index(address) else { return refuse(404, "not_found") }
        let tag = etag(address)
        if request.headers["If-None-Match"] == tag { return HTTPResponse(status: 304, headers: ["etag": tag]) }
        // As a host does: the blank rows under the last one are left out and counted, and the
        // cursor stands after the last row's text.
        let text = content[address] ?? ""
        let rows = text.split(separator: "\n", omittingEmptySubsequences: false)
        let height = panes[i]["height"] as? Int ?? 24
        var pane = panes[i]
        pane["cursor_y"] = min(max(rows.count, 1), height)
        pane["cursor_x"] = min(Ansi.plain(String(rows.last ?? "")).count + 1, pane["width"] as? Int ?? 80)
        return json(200, ["pane": pane, "content": text, "trimmed": max(height - rows.count, 0)], etag: tag)
    }

    private func note(_ address: String, _ kind: String) {
        seq += 1
        let p = index(address).map { panes[$0] } ?? [:]
        events.append(["seq": seq, "at": Int64(Date().timeIntervalSince1970), "host": p["host"] ?? "", "address": address,
                       "pane_id": p["pane_id"] ?? "", "alias": p["alias"] ?? "", "kind": kind, "text": ""])
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        let path = request.url.path
        let query = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if path == "/v1/events" {
            // A long poll: held for a moment, then whatever happened since the cursor.
            // Without a cursor the answer is the cursor to start from, at once.
            if let after = query.first(where: { $0.name == "after" })?.value.flatMap({ Int64($0) }) {
                for _ in 0..<10 {
                    let waiting = lock.withLock { events.contains { ($0["seq"] as? Int64 ?? 0) > after } }
                    if waiting || Task.isCancelled { break }
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
            }
        }
        return lock.withLock { answer(request, path, query) }
    }

    private func answer(_ request: HTTPRequest, _ path: String, _ query: [URLQueryItem]) -> HTTPResponse {
        requests.append("\(request.method) \(path)")
        guard request.headers["Authorization"] == "Bearer \(FixtureHub.token)" else { return refuse(401, "unauthorized") }
        guard path.hasPrefix("/v1/") else { return refuse(404, "not_found") }
        let rest = String(path.dropFirst(4))
        let body = request.body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] ?? [:]
        switch (request.method, rest) {
        case ("GET", "hosts"): return json(200, ["hosts": hosts])
        case ("GET", "panes"): return json(200, ["panes": panes])
        case ("GET", "inbox"): return json(200, ["inbox": panes.filter { $0["attention"] != nil }])
        case ("GET", "talk"): return json(200, ["talk": talk])
        case ("GET", "me"): return json(200, ["admin": false])
        case ("GET", "transcribe"): return transcriber ? HTTPResponse(status: 204) : refuse(404, "not_found")
        case ("POST", "transcribe"):
            // As the hub: a writer's call, a WAV of half a second at least, one per five seconds.
            guard transcriber else { return refuse(404, "not_found") }
            guard panes.contains(where: { $0["mode"] as? String == "write" }) else { return refuse(403, "forbidden") }
            let wav = request.body ?? Data()
            guard wav.prefix(4) == Data("RIFF".utf8), Clip.longEnough(wav) else { return refuse(400, "bad_input") }
            if let last = lastClip, Date().timeIntervalSince(last) < 5 { return refuse(429, "rate_limited") }
            lastClip = Date()
            clipSizes.append(wav.count)
            return json(200, ["text": FixtureHub.heard])
        case ("GET", "events"):
            let after = query.first { $0.name == "after" }?.value.flatMap { Int64($0) } ?? seq
            return json(200, ["events": events.filter { ($0["seq"] as? Int64 ?? 0) > after }, "next": seq])
        default: break
        }
        guard rest.hasPrefix("panes/") else { return refuse(404, "not_found") }
        var address = String(rest.dropFirst(6))
        var verb = ""
        for v in ["input", "answer", "later", "resize", "alias", "mail", "close", "files"] where address.hasSuffix("/" + v) {
            verb = v
            address = String(address.dropLast(v.count + 1))
        }
        guard Address.valid(address), let i = index(address) else { return refuse(404, "not_found") }
        if request.method == "GET" && verb.isEmpty { return read(address, request) }
        if request.method == "GET" && verb == "mail" { return json(200, ["mail": []]) }
        if request.method == "GET" && verb == "files" { return panes[i]["mode"] as? String == "write" ? HTTPResponse(status: 204) : refuse(403, "read_only") }
        guard request.method == "POST", !verb.isEmpty else { return refuse(404, "not_found") }
        if panes[i]["mode"] as? String != "write" { return refuse(403, "read_only") }
        switch verb {
        case "files":
            // Made up, as every path here: where a host's agent would have put the file.
            let n = request.body?.count ?? 0
            guard n > 0 else { return refuse(400, "bad_input") }
            return json(200, ["path": "~/.muxway/inbox/20261208-120000-fixture.png", "bytes": n])
        case "input":
            var text = content[address] ?? ""
            if let typed = body["text"] as? String {
                text += typed
            } else if let key = body["key"] as? String {
                guard Input.isKey(key) else { return refuse(400, "bad_input") }
                if key == "Enter" { text += "\n$ " } else if key == "C-c" { text += "^C\n$ " }
            } else if let m = body["mouse"] as? [String: Any] {
                // Taken only where the program asked for the mouse, as the host's agent does.
                guard panes[i]["mouse"] as? Bool == true, let button = m["button"] as? String,
                      let x = m["x"] as? Int, let y = m["y"] as? Int else { return refuse(400, "bad_input") }
                let count = m["count"] as? Int ?? 1
                guard Input.isMouse(button, x, y, count), !(countless && m["count"] != nil) else { return refuse(400, "bad_input") }
                mice.append("\(button) \(x),\(y) \(count)")
                return HTTPResponse(status: 204)
            } else {
                return refuse(400, "bad_input")
            }
            content[address] = text
            note(address, "working")
            if query.contains(where: { $0.name == "read" && $0.value == "1" }) { return read(address, HTTPRequest(method: "GET", url: request.url, maxBody: 0)) }
            return HTTPResponse(status: 204)
        case "answer":
            guard let a = panes[i]["attention"] as? [String: Any], let choices = a["choices"] as? [String],
                  let choice = body["choice"] as? String, choices.contains(choice) else { return refuse(409, "no_question") }
            panes[i]["attention"] = nil
            content[address] = (content[address] ?? "") + "\n> \(choice)\n"
            note(address, "working")
            return HTTPResponse(status: 204)
        case "later":
            let on = body["later"] as? Bool ?? false
            panes[i]["later"] = on
            panes[i]["later_at"] = on ? Int64(Date().timeIntervalSince1970) : 0
            note(address, "later")
            return HTTPResponse(status: 204)
        case "resize":
            if let cols = body["cols"] as? Int, let rows = body["rows"] as? Int, (20...500).contains(cols), (5...300).contains(rows) {
                panes[i]["width"] = cols
                panes[i]["height"] = rows
                panes[i]["cursor_y"] = min(panes[i]["cursor_y"] as? Int ?? 1, rows)
            }
            return json(200, ["pane": panes[i]])
        case "alias":
            guard let alias = body["alias"] as? String, Lens.alias.matches(alias) else { return refuse(400, "bad_alias") }
            panes[i]["alias"] = alias
            return json(200, ["pane": panes[i]])
        case "close":
            leave(address)
            return HTTPResponse(status: 204)
        case "mail":
            guard let text = body["text"] as? String, !text.isEmpty else { return refuse(400, "bad_input") }
            seq += 1
            return json(201, ["mail": ["id": seq]])
        default:
            return refuse(404, "not_found")
        }
    }
}
#endif
