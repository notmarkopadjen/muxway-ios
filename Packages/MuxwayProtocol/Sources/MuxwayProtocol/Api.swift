import Foundation

/// The hub's client calls, protocol v1, JSON. Every call suspends until the hub answers; what
/// carries it there is the `Transport`. The token travels in Authorization only and never in a
/// URL, a log or an error.
///
/// A call throws `ApiError` for what the hub or the network said, and `Api.Invalid` (or
/// `Files.Invalid`, for a file) for an argument that never leaves this client.
public final class Api: Sendable, MouseSender {
    public static let maxBody = 2 * 1024 * 1024
    public static let maxEtag = 256
    private static let readTimeout: TimeInterval = 40
    /// The hub gives the transcriber ninety seconds.
    private static let transcribeTimeout: TimeInterval = 95
    /// The hub holds an upload while the agent writes the file.
    private static let fileTimeout: TimeInterval = 60
    /// The largest file the inbox or a preview root serves.
    private static let maxFile = 8 * 1024 * 1024
    private static let maxPath = 1024
    /// The rows a read may ask for, as the hub bounds them.
    public static let maxLines = 2000
    /// What a client may name a session it starts.
    public static let sessionName = Rx("^[a-z0-9_-]{1,32}$")

    /// A layout string as tmux writes it: the checksum, then cells of digits, `x,{}[]` and ids.
    public static let layout = Rx("^[0-9a-f]{4},[0-9x,{}\\[\\]]+$")
    private static let sessionId = Rx("^[A-Za-z0-9_-]{1,16}$")

    /// An argument a call refuses before anything is sent; `what` names it.
    public struct Invalid: Error, Equatable, Sendable {
        public let what: String
        public init(what: String) { self.what = what }
    }

    private let baseUrl: String
    private let token: String
    private let userAgent: String
    private let transport: Transport

    public init(baseUrl: String, token: String, userAgent: String, transport: Transport = URLSessionTransport()) {
        self.baseUrl = baseUrl
        self.token = token
        self.userAgent = userAgent
        self.transport = transport
    }

    public func hosts() async throws -> [Host] { try Json.hosts(try await get("hosts").body) }

    public func panes() async throws -> [Pane] { try Json.panes(try await get("panes").body) }

    /// Nil when the pane has not changed since `etag`. Colour sequences are kept for `Ansi`.
    public func read(_ address: String, lines: Int, etag: String?) async throws -> PaneRead? {
        let r = try await get("panes/\(Api.encode(address))?lines=\(lines)&ansi=1", etag: etag)
        if r.status == 304 { return nil }
        return try Json.read(r.body, etag: r.etag)
    }

    /// Types `text`. With `lines` the pane's screen comes back on the answer (`?read=1`, the view's
    /// lines, colours kept), the frame a read would give; nil when the hub answered no screen
    /// (`204`: a hub older than 2026-11-09), and the caller reads as before. `brief` says the
    /// answer will be read on a small screen; only for a host that lists `brief`, since a hub
    /// that does not know the field refuses the text.
    @discardableResult
    public func type(_ address: String, text: String, lines: Int = 0, client: String? = nil, brief: Bool = false) async throws -> PaneRead? {
        let clean = Input.typed(text)
        try Api.require(!clean.isEmpty && Input.utf8Length(clean) <= Input.maxTextBytes, "text length")
        if let client { try Api.require(client == Label.of(client), "client") }
        return try await input(address, Json.text(clean, client: client, brief: brief), lines)
    }

    /// Sends the named key; with `lines` the screen comes back as `type` says.
    @discardableResult
    public func key(_ address: String, name: String, lines: Int = 0, client: String? = nil) async throws -> PaneRead? {
        try Api.require(Input.isKey(name), "unknown key")
        if let client { try Api.require(client == Label.of(client), "client") }
        return try await input(address, Json.key(name, client: client), lines)
    }

    private func input(_ address: String, _ json: String, _ lines: Int) async throws -> PaneRead? {
        if lines <= 0 {
            _ = try await post("panes/\(Api.encode(address))/input", json)
            return nil
        }
        try Api.require(lines >= 1 && lines <= Api.maxLines, "lines")
        let r = try await post("panes/\(Api.encode(address))/input?read=1&lines=\(lines)&ansi=1", json)
        return r.status == 200 && !r.body.isEmpty ? try Json.read(r.body, etag: r.etag) : nil
    }

    /// One of the fixed answers of the question the pane asked; a write, the choice as the listing carried it.
    public func answer(_ address: String, choice: String) async throws {
        try Api.require(Input.isChoice(choice), "choice")
        _ = try await post("panes/\(Api.encode(address))/answer", Json.choice(choice))
    }

    /// Parks the pane for later, or wakes it: the owner's mark on the host, a write like an answer.
    public func later(_ address: String, on: Bool) async throws {
        _ = try await post("panes/\(Api.encode(address))/later", Json.later(on))
    }

    /// Every pane the token may read that waits for someone, oldest first, the parked ones after.
    public func inbox() async throws -> [Pane] { try Json.inbox(try await get("inbox").body) }

    /// The mail a pane's process holds, read and unread, oldest first; a reader's call.
    public func mailbox(_ address: String) async throws -> [Letter] {
        try Json.mailbox(try await get("panes/\(Api.encode(address))/mail").body)
    }

    /// What panes said to panes, mail and typed, the last hundred entries, oldest first.
    public func talk() async throws -> [TalkEntry] { try Json.talk(try await get("talk?limit=\(MailRows.maxEntries)").body) }

    /// A message for the pane's process, held by its host and never typed. The owner is no pane,
    /// so it carries no origin and the process reads it as from you. The mail's id.
    @discardableResult
    public func mail(_ address: String, text: String) async throws -> Int64 {
        let clean = Input.typed(text)
        try Api.require(!clean.isEmpty && clean.utf16.count <= MailRows.maxText, "text length")
        return try Json.mailed(try await post("panes/\(Api.encode(address))/mail", Json.text(clean)).body)
    }

    /// Shares the pane read-only: a link and a password for one person, for `ttl` seconds; a
    /// writer's call on a writable pane. The share, with its password this once.
    public func share(_ address: String, ttl: Int, password: String) async throws -> Share {
        try Api.require(ttl >= Shares.minTtl && ttl <= Shares.maxTtl, "ttl")
        try Api.require(Shares.validPassword(password), "password")
        return try Json.share(try await post("panes/\(Api.encode(address))/shares", Json.shareBody(ttl, password: password)).body)
    }

    /// The token's live shares, soonest to end first; 404 on a hub older than shares.
    public func shares() async throws -> [Share] { try Json.shares(try await get("shares").body) }

    /// Ends a share, and every observer's session with it.
    public func revokeShare(_ id: String) async throws {
        try Api.require(Shares.id.matches(id), "share id")
        _ = try await call("DELETE", "shares/\(id)")
    }

    /// A mouse button at a cell (1-based) of the pane, the wheel turned `count` notches; a hub
    /// without mouse input answers bad_json, one from before the count bad_input to a count.
    public func mouse(_ address: String, button: String, x: Int, y: Int, count: Int = 1, client: String? = nil) async throws {
        try Api.require(Input.isMouse(button, x, y, count), "mouse")
        if let client { try Api.require(client == Label.of(client), "client") }
        _ = try await post("panes/\(Api.encode(address))/input", Json.mouse(button, x: x, y: y, count: count, client: client))
    }

    /// Sizes the pane on the host, as a terminal would; answers the pane as listed afterwards.
    /// With `window` the whole window takes the size, and with `zoom` the pane is shown alone in
    /// it, as tmux's own zoom does, so no neighbour is squeezed. A `layout`, with the window
    /// scope only, lays the window's panes out as the tiles are: a tmux layout string naming
    /// exactly the window's panes; the answer then lists them all. On a host that lists `move`
    /// a layout of another shape than the window moves its panes only with `move`, and without
    /// it is dropped (`Resized.layoutDropped`); `move` is for such a host alone, since a hub
    /// that does not know the field refuses the request.
    @discardableResult
    public func resize(_ address: String, cols: Int, rows: Int, window: Bool = false, zoom: Bool = false, layout: String? = nil,
                       client: String? = nil, move: Bool = false) async throws -> Resized {
        try Api.require(cols >= 20 && cols <= 500 && rows >= 5 && rows <= 300, "size")
        if let layout {
            try Api.require(window && layout.utf16.count <= WindowLayout.maxBytes && Api.layout.matches(layout), "layout")
        }
        try Api.require(!move || layout != nil, "move")
        if let client { try Api.require(client == Label.of(client), "client") }
        let body = Json.size(cols, rows: rows, window: window, zoom: zoom, layout: layout, client: client, move: move)
        return try Json.resized(try await post("panes/\(Api.encode(address))/resize", body).body)
    }

    /// Lays the pane's window out as `layout` at the size it has, with fit off; the window's panes when they moved.
    @discardableResult
    public func arrange(_ address: String, layout: String) async throws -> Resized {
        try Api.require(layout.utf16.count <= WindowLayout.maxBytes && Api.layout.matches(layout), "layout")
        return try Json.resized(try await post("panes/\(Api.encode(address))/resize", Json.arrange(layout)).body)
    }

    /// One more pane in a window, beside ("h") or below ("v") a pane there you may type into; the new pane.
    @discardableResult
    public func split(_ host: String, session: String, window: Int, direction: String) async throws -> Pane {
        try Api.require(direction == "h" || direction == "v", "direction")
        return try Json.resized(try await post("windows/\(Api.encode("\(host)/\(session)"))/\(window)/panes", Json.direction(direction)).body).pane
    }

    /// A session on a host whose agent allows it, named `name`; its first pane.
    @discardableResult
    public func newSession(_ host: String, name: String) async throws -> Pane {
        try Api.require(Api.sessionName.matches(name), "session name")
        return try Json.resized(try await post("hosts/\(Api.encode(host))/sessions", Json.name(name)).body).pane
    }

    /// Names the pane, for a writer on a host that renames; empty takes the name away. The pane as listed after.
    @discardableResult
    public func rename(_ address: String, alias: String) async throws -> Pane {
        try Api.require(Lens.alias.matches(alias), "alias")
        return try Json.resized(try await post("panes/\(Api.encode(address))/alias", Json.alias(alias)).body).pane
    }

    /// Closes the pane on its host, ending what runs in it; where the agent allows it.
    public func closePane(_ address: String) async throws {
        _ = try await post("panes/\(Api.encode(address))/close", "{}")
    }

    /// Gives the pane and its window back to tmux's own sizing.
    public func release(_ address: String) async throws {
        _ = try await post("panes/\(Api.encode(address))/resize", Json.fitAuto())
    }

    /// Whether the hub has a transcriber: 204 says yes, 404 no.
    public func hasTranscriber() async throws -> Bool {
        do {
            return try await get("transcribe").status == 204
        } catch let e as ApiError {
            if e.code == "not_found" { return false }
            throw e
        }
    }

    /// A spoken clip, as `Clip.wav` makes it, to the hub's transcriber; the text it heard.
    public func transcribe(_ wav: Data) async throws -> String {
        try Api.require(wav.count >= 45 && wav.count <= 4 << 20, "clip size")
        return try Json.transcript(try await call("POST", "transcribe", body: wav, contentType: "audio/wav", timeout: Api.transcribeTimeout).body)
    }

    /// Whether the pane takes files: 204 says yes; a refusal (no inbox, read only, no such pane) no.
    public func takesFiles(_ address: String) async throws -> Bool {
        do {
            return try await get("panes/\(Api.encode(address))/files").status == 204
        } catch let e as ApiError {
            if e.status > 0 { return false }
            throw e
        }
    }

    /// A file for the pane's program, into its host's inbox; where it went. Of the device's name only `ext` is sent.
    public func sendFile(_ address: String, data: Data, type: String, ext: String? = nil) async throws -> Sent {
        let part = try Files.multipart(data, type: type, ext: ext)
        let r = try await call("POST", "panes/\(Api.encode(address))/files", body: part.body, contentType: part.contentType, timeout: Api.fileTimeout)
        return try Json.sent(r.body)
    }

    /// One file of the host's inbox back, by the name the agent gave it.
    public func readFile(_ address: String, name: String) async throws -> Fetched {
        try await fetch("panes/\(Api.encode(address))/files/\(Api.encode(name))")
    }

    /// A file a pane printed the path of, from under the host's preview roots; a writer's call.
    public func previewFile(_ address: String, path: String) async throws -> Fetched {
        try await fetch("panes/\(Api.encode(address))/preview?path=\(Api.query(path))")
    }

    /// The pane's own directory, listed by the host for a writer; nil when unchanged since `etag`.
    public func dir(_ address: String, etag: String?) async throws -> (listing: Listing, etag: String)? {
        let r = try await get("panes/\(Api.encode(address))/dir", etag: etag)
        if r.status == 304 { return nil }
        return (try Json.listing(r.body), r.etag)
    }

    /// Git's view of the repository the pane works in, on a host with preview roots; a writer's call.
    public func git(_ address: String) async throws -> ChangeSet {
        try Json.changes(try await get("panes/\(Api.encode(address))/git").body)
    }

    /// One change's diff against the last commit, for a path the status listed.
    public func gitDiff(_ address: String, path: String) async throws -> Diff {
        try Api.require(Changes.askable(path), "path")
        return try Json.diff(try await get("panes/\(Api.encode(address))/git/diff?path=\(Api.query(path))").body)
    }

    private func fetch(_ path: String) async throws -> Fetched {
        let r = try await send("GET", path, headers: ["Authorization": "Bearer \(token)", "User-Agent": userAgent],
                               body: nil, timeout: Api.fileTimeout, maxBody: Api.maxFile)
        if r.status != 200 { throw ApiError(status: r.status, code: Json.error(Api.text(r.body))) }
        if r.cut || r.body.count > Api.maxFile { throw ApiError(status: 0, code: "bad_answer") }
        let named = r.headers["content-type"] ?? "application/octet-stream"
        let type = JavaText.trim(JavaText.split(named, ";").first ?? "").lowercased()
        return Fetched(type: type, bytes: r.body, found: Api.foundOf(r.headers["muxway-file"]))
    }

    /// A query value, percent-encoded but for the unreserved characters.
    private static func query(_ s: String) -> String { percent(s, keep: "-._~") }

    /// Whether this token carries the admin grant.
    public func isAdmin() async throws -> Bool { try Json.admin(try await get("me").body) }

    /// The hub's latest log lines; admin only.
    public func adminLog(_ limit: Int = 200) async throws -> [LogLine] {
        try Api.require(limit >= 1 && limit <= 500, "limit")
        return try Json.log(try await get("admin/log?limit=\(limit)").body)
    }

    /// Who is connected; admin only.
    public func adminClients() async throws -> [AdminClient] { try Json.clients(try await get("admin/overview").body) }

    /// Ends one browser session; admin only.
    public func endSession(_ id: String) async throws {
        try Api.require(Api.sessionId.matches(id), "session id")
        _ = try await call("DELETE", "admin/sessions/\(id)")
    }

    /// The desk, the view the owner's clients share; nil when unchanged since `etag`. A hub older than desks answers `404`.
    public func desk(_ etag: String?) async throws -> (desk: Desk, etag: String)? {
        let r = try await get("desk", etag: etag)
        if r.status == 304 { return nil }
        return (try Json.desk(r.body), r.etag)
    }

    /// Replaces the desk with `d`; the desk as the hub stored it, with its `rev`. A writer's call.
    @discardableResult
    public func putDesk(_ d: Desk) async throws -> Desk {
        try Api.require(d.panes.count <= Desks.maxPanes && d.order.count <= Desks.maxOrder, "desk")
        let body = Json.deskBody(d)
        try Api.require(body.utf16.count <= 8 * 1024, "desk size")
        return try Json.desk(try await call("PUT", "desk", body: Data(body.utf8), contentType: "application/json").body)
    }

    /// The colours the owner pinned on directories, and the answer's tag; nil when unchanged
    /// since `etag`. A writer's call: a reader is answered `403 read_only`, and a hub older than
    /// the map `404`, where the formula alone colours.
    public func colours(_ etag: String?) async throws -> (map: ColourMap, etag: String)? {
        let r = try await get("colours", etag: etag)
        if r.status == 304 { return nil }
        return (try Json.colours(r.body), r.etag)
    }

    /// The events after `after`, the hub holding the request up to `wait` seconds while there are none.
    public func events(_ after: Int64?, wait: Int, limit: Int = 50) async throws -> Events {
        var q = "events?wait=\(wait)&limit=\(limit)"
        if let after { q += "&after=\(after)" }
        // The hub may hold the answer for the whole wait: the request outlasts it.
        return try Json.events(try await call("GET", q, timeout: max(Api.readTimeout, TimeInterval(wait) + 10)).body)
    }

    private struct Response {
        let status: Int
        let body: String
        let etag: String
    }

    /// A file's bytes as the hub serves them, with the type its name says; `found` is the file's path on the host when it came from elsewhere in the pane's repository, else empty.
    public struct Fetched: Equatable, Sendable {
        public var type: String
        public var bytes: Data
        public var found: String
        public init(type: String, bytes: Data, found: String = "") { self.type = type; self.bytes = bytes; self.found = found }
    }

    private func get(_ path: String, etag: String? = nil) async throws -> Response { try await call("GET", path, etag: etag) }

    private func post(_ path: String, _ json: String) async throws -> Response {
        try await call("POST", path, body: Data(json.utf8), contentType: "application/json")
    }

    private func call(_ method: String, _ path: String, body: Data? = nil, contentType: String? = nil, etag: String? = nil,
                      timeout: TimeInterval = Api.readTimeout) async throws -> Response {
        var headers = ["Authorization": "Bearer \(token)", "Accept": "application/json", "User-Agent": userAgent]
        if let etag, !etag.isEmpty { headers["If-None-Match"] = etag }
        if body != nil, let contentType { headers["Content-Type"] = contentType }
        let r = try await send(method, path, headers: headers, body: body, timeout: timeout, maxBody: Api.maxBody)
        let text = r.status == 204 || r.status == 304 ? "" : Api.text(r.body)
        if r.status == 200 || r.status == 201 || r.status == 204 || r.status == 304 {
            return Response(status: r.status, body: text, etag: Api.etagOf(r.headers["etag"]))
        }
        throw ApiError(status: r.status, code: Json.error(text))
    }

    /// One request through the transport. An address that is none is no connection; a header
    /// that cannot be one (a tag with a line break in it) is a bad answer, not a request.
    private func send(_ method: String, _ path: String, headers: [String: String], body: Data?, timeout: TimeInterval,
                      maxBody: Int) async throws -> HTTPResponse {
        guard let url = URL(string: "\(baseUrl)/v1/\(path)") else { throw ApiError(status: 0, code: "offline") }
        guard headers.values.allSatisfy(Api.headerValue) else { throw ApiError(status: 0, code: "bad_answer") }
        do {
            return try await transport.send(HTTPRequest(method: method, url: url, headers: headers, body: body, timeout: timeout, maxBody: maxBody))
        } catch let e as ApiError {
            throw e
        } catch {
            throw ApiError(status: 0, code: "offline")
        }
    }

    /// Whether `s` may travel as a header's value: no control character, so no second header.
    private static func headerValue(_ s: String) -> Bool {
        !s.unicodeScalars.contains { ($0.value < 0x20 && $0 != "\t") || $0.value == 0x7f }
    }

    /// At most `maxBody` bytes of an answer as text; whatever follows is dropped.
    private static func text(_ body: Data) -> String { String(decoding: body.prefix(maxBody), as: UTF8.self) }

    /// The path a preview was found at is shown as text, so it is cleaned and bounded as a path the hub names is.
    private static func foundOf(_ raw: String?) -> String {
        guard let raw else { return "" }
        let p = Input.printable(raw)
        return p.utf16.count > maxPath ? "" : p
    }

    /// An ETag goes back to the hub as a header, so only printable ASCII of a sane length is kept.
    private static func etagOf(_ raw: String?) -> String {
        guard let t = raw else { return "" }
        if t.utf16.count > maxEtag || t.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value > 0x7e }) { return "" }
        return t
    }

    /// Percent-encodes every path segment of an address, keeping / and @.
    private static func encode(_ address: String) -> String {
        JavaText.split(address, "/").map { percent($0, keep: "-._~@") }.joined(separator: "/")
    }

    private static let hex: [Unicode.Scalar] = Array("0123456789ABCDEF".unicodeScalars)

    /// `s` byte by byte: ASCII letters, digits and the characters of `keep` as they are, the rest as `%XX`.
    private static func percent(_ s: String, keep: String) -> String {
        var out = String.UnicodeScalarView()
        for b in s.utf8 {
            let k = Unicode.Scalar(b)
            let plain = (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5a) || (b >= 0x61 && b <= 0x7a)
            if plain || (b < 0x80 && keep.unicodeScalars.contains(k)) {
                out.append(k)
            } else {
                out.append("%")
                out.append(hex[Int(b >> 4)])
                out.append(hex[Int(b & 15)])
            }
        }
        return String(out)
    }

    private static func require(_ ok: Bool, _ what: String) throws {
        if !ok { throw Invalid(what: what) }
    }
}
