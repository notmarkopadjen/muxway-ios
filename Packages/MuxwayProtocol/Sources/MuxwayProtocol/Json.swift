import Foundation

/// The hub's JSON, read defensively: a missing field is a default, a wrong type is an error.
public enum Json {
    public static func hosts(_ body: String) throws -> [Host] {
        let o = try parse(body)
        return try list(o["hosts"]) {
            Host(name: $0.optString("name"), online: $0.optBoolean("online"), sessions: $0.optBoolean("sessions"), close: $0.optBoolean("close"),
                 keys: $0.optInt("keys"), preview: $0.optBoolean("preview"), ask: $0.optBoolean("ask"), dir: $0.optBoolean("dir"),
                 rename: $0.optBoolean("rename"), later: $0.optBoolean("later"), mail: $0.optBoolean("mail"), move: $0.optBoolean("move"),
                 brief: $0.optBoolean("brief"))
        }
    }

    public static func panes(_ body: String) throws -> [Pane] {
        let o = try parse(body)
        return try list(o["panes"]) { pane($0) }
    }

    public static func read(_ body: String, etag: String) throws -> PaneRead {
        let o = try parse(body)
        return PaneRead(pane: pane(try object(o, "pane")), content: Ansi.keep(o.optString("content")), etag: etag, trimmed: max(o.optInt("trimmed"), 0))
    }

    public static func events(_ body: String) throws -> Events {
        let o = try parse(body)
        let events = try list(o["events"]) {
            Event(seq: $0.optLong("seq"), at: $0.optLong("at"), host: $0.optString("host"), address: $0.optString("address"),
                  paneId: $0.optString("pane_id"), alias: $0.optString("alias"), kind: $0.optString("kind"),
                  text: Input.printable($0.optString("text")), choices: choices($0))
        }
        return Events(events: events, next: o.optLong("next"))
    }

    /// The inbox: the panes that wait, as the hub orders them, oldest first, the parked ones after; a parked entry may carry no attention.
    public static func inbox(_ body: String) throws -> [Pane] {
        let o = try parse(body)
        return try list(o["inbox"]) { pane($0) }
    }

    /// A question's choices, only when they fit what the hub itself allows.
    private static func choices(_ o: WireValue) -> [String] {
        guard let arr = o.optArray("choices") else { return [] }
        if arr.count > Input.maxChoices { return [] }
        return Input.choices(arr.map { $0.string })
    }

    /// The mail a pane holds, oldest first, as the hub lists it: texts keep their lines, tabs made spaces,
    /// and lose every other control character, an origin the protocol does not spell is dropped.
    public static func mailbox(_ body: String) throws -> [Letter] {
        let o = try parse(body)
        let all = try list(o["mail"]) {
            Letter(id: max($0.optLong("id"), 0), at: $0.optLong("at"), actor: actor($0), from: end(sub($0, "from")),
                   text: mailText($0.optString("text"), MailRows.maxText), readAt: max($0.optLong("read_at"), 0),
                   replyTo: max($0.optLong("reply_to"), 0), replied: $0.optBoolean("replied"))
        }
        return Array(all.prefix(MailRows.maxLetters))
    }

    /// The talk feed, oldest first; an entry whose destination the protocol does not spell is left out.
    public static func talk(_ body: String) throws -> [TalkEntry] {
        let o = try parse(body)
        let all: [TalkEntry?] = try list(o["talk"]) {
            guard let to = end(sub($0, "to")) else { return nil }
            return TalkEntry(seq: $0.optLong("seq"), at: $0.optLong("at"), actor: actor($0), from: end(sub($0, "from")), to: to,
                             kind: JavaText.take(Input.printable($0.optString("kind")), 16), bytes: max($0.optInt("bytes"), 0),
                             text: mailText($0.optString("text"), MailRows.maxExcerpt), id: max($0.optLong("id"), 0),
                             replyTo: max($0.optLong("reply_to"), 0))
        }
        return Array(all.compactMap { $0 }.prefix(MailRows.maxEntries))
    }

    /// The share the hub made, with its password, this once.
    public static func share(_ body: String) throws -> Share {
        let o = try parse(body)
        guard let s = shareOf(try object(o, "share")) else { throw bad }
        return s
    }

    /// The token's live shares, soonest to end first; one with an id the protocol does not spell is left out.
    public static func shares(_ body: String) throws -> [Share] {
        let o = try parse(body)
        return Array(try list(o["shares"]) { shareOf($0) }.compactMap { $0 }.prefix(200))
    }

    /// A share as the hub lists it: an id in the protocol's alphabet, a link only when it is a web address.
    private static func shareOf(_ o: WireValue) -> Share? {
        let id = o.optString("id")
        if !Shares.id.matches(id) { return nil }
        var url = JavaText.take(Input.printable(o.optString("url")), Shares.maxUrl)
        if !JavaText.starts(url, "https://") && !JavaText.starts(url, "http://") { url = "" }
        return Share(id: id, url: url, password: JavaText.take(Input.printable(o.optString("password")), Shares.maxPassword),
                     expires: max(o.optLong("expires"), 0), host: JavaText.take(o.optString("host"), 32),
                     paneId: JavaText.take(o.optString("pane_id"), 16), address: JavaText.take(o.optString("address"), 200),
                     watching: max(o.optInt("watching"), 0))
    }

    public static func shareBody(_ ttl: Int, password: String) -> String {
        WireValue.write([("ttl", .int(Int64(ttl))), ("password", .string(password))])
    }

    /// The id of a mail the hub took.
    public static func mailed(_ body: String) throws -> Int64 {
        let o = try parse(body)
        return max(try object(o, "mail").optLong("id"), 0)
    }

    private static func actor(_ o: WireValue) -> String {
        JavaText.take(Input.printable(sub(o, "actor")?.optString("name") ?? ""), 64)
    }

    /// A pane at one end of a write: only an address the protocol spells, else nothing.
    private static func end(_ o: WireValue?) -> End? {
        guard let o else { return nil }
        let address = o.optString("address")
        if !Address.valid(address) { return nil }
        return End(host: JavaText.take(o.optString("host"), 32), address: address, paneId: JavaText.take(o.optString("pane_id"), 16),
                   alias: JavaText.take(o.optString("alias"), 32))
    }

    /// A mail's text as it is shown: lines kept, tabs made spaces, the rest of the control characters gone, cut at `max`.
    private static func mailText(_ s: String, _ max: Int) -> String { JavaText.take(Input.screen(s), max) }

    /// Whether `/v1/me` names an admin.
    public static func admin(_ body: String) throws -> Bool { try parse(body).optBoolean("admin") }

    public static func log(_ body: String) throws -> [LogLine] {
        let o = try parse(body)
        return try list(o["records"]) {
            var attrs: [String: String] = [:]
            if let a = $0.optObject("attrs") {
                for k in a.keys.sorted() { attrs[Input.printable(k)] = Input.printable(a[k]?.string ?? "") }
            }
            return LogLine(seq: $0.optLong("seq"), at: $0.optLong("at"), level: $0.optString("level"), msg: Input.printable($0.optString("msg")), attrs: attrs)
        }
    }

    /// The overview's clients, each with its token's or user's name.
    public static func clients(_ body: String) throws -> [AdminClient] {
        let o = try parse(body)
        var names: [String: String] = [:]
        _ = try list(o["tokens"]) { names[$0.optString("id")] = $0.optString("name") }
        _ = try list(o["users"]) { names[$0.optString("id")] = $0.optString("email") }
        return try list(o["clients"]) {
            let principal = $0.optString("principal")
            return AdminClient(kind: $0.optString("kind"), id: $0.optString("id"), client: Input.printable($0.optString("client")),
                               who: Input.printable(names[principal] ?? principal), addr: $0.optString("addr"),
                               since: $0.optLong("since"), seen: $0.optLong("seen"))
        }
    }

    /// Where a file went: the path, cleaned as everything shown is, and the bytes the hub took.
    public static func sent(_ body: String) throws -> Sent {
        let o = try parse(body)
        guard case let .string(raw)? = o["path"] else { throw bad }
        let path = Input.printable(raw)
        if path.isEmpty || path.utf16.count > 1024 { throw bad }
        return Sent(path: path, bytes: o.optLong("bytes"))
    }

    /// The repository's changes: names cleaned as everything shown is, a kind the client knows or `modified`.
    public static func changes(_ body: String) throws -> ChangeSet {
        let o = try parse(body)
        let entries: [Change] = try list(o["entries"]) {
            let path = JavaText.take(Input.printable($0.optString("path")), 1024)
            if path.isEmpty { throw bad }
            let kind = $0.optString("kind")
            return Change(path: path, kind: Changes.kinds.contains(kind) ? kind : "modified", staged: $0.optBoolean("staged"),
                          from: JavaText.take(Input.printable($0.optString("from")), 1024))
        }
        return ChangeSet(
            root: JavaText.take(Input.printable(o.optString("root")), 1024),
            branch: JavaText.take(Input.printable(o.optString("branch")), 256),
            ahead: max(o.optInt("ahead"), 0),
            behind: max(o.optInt("behind"), 0),
            truncated: o.optBoolean("truncated"),
            entries: Array(entries.prefix(2000))
        )
    }

    /// A diff as text, control characters but tabs and newlines dropped.
    public static func diff(_ body: String) throws -> Diff {
        let o = try parse(body)
        let text = JavaText.take(o.optString("diff"), 2 << 20).unicodeScalars.filter { $0 == "\n" || $0 == "\t" || ($0.value >= 0x20 && $0.value != 0x7f) }
        return Diff(diff: JavaText.string(text), binary: o.optBoolean("binary"), cut: o.optBoolean("cut"))
    }

    /// The transcriber's text, cleaned as typed text is.
    public static func transcript(_ body: String) throws -> String { Input.typed(try parse(body).optString("text")) }

    /// The desk as the hub keeps it, read defensively: addresses by the grammar and bounded in
    /// number, the focus among the panes, an arrangement of the six, a tree whose leaves are the
    /// panes and whose keys are bounded (else none, and no `custom`), weights in range (else none),
    /// `by` cleaned and bounded. A hub's answer that is no desk is a bad answer.
    public static func desk(_ body: String) throws -> Desk { deskOf(try object(try parse(body), "desk")) }

    private static func deskOf(_ o: WireValue) -> Desk {
        func addresses(_ name: String, _ max: Int) -> [String] {
            guard let arr = o.optArray(name) else { return [] }
            var out: [String] = []
            for e in arr {
                let a = e.string
                if Address.valid(a) && !out.contains(a) { out.append(a) }
            }
            return out.count > max ? [] : out
        }
        let named = o.optString("view")
        let view = named == "panes" || named == "window" || named == "list" ? named : "panes"
        let panes = view == "panes" ? addresses("panes", Desks.maxPanes) : []
        var arrangement = o.optString("arrangement")
        if !Desks.arrangements.contains(arrangement) { arrangement = "" }
        var tree = o["tree"].flatMap { treeOf($0) }
        if let t = tree, !Desks.validTree(t, n: panes.count) { tree = nil }
        if tree == nil && arrangement == "custom" { arrangement = "" }
        var weights: [String: [Double]] = [:]
        for (k, v) in o.optObject("weights") ?? [:] {
            guard case let .array(arr) = v else { continue }
            weights[k] = arr.map { number($0) ?? -1 }
        }
        let window = o.optString("window")
        let focused = o.optString("focused")
        return Desk(
            view: view,
            panes: panes,
            focused: Address.valid(focused) && (view == "window" || panes.contains(focused)) ? focused : "",
            arrangement: panes.count > 1 ? arrangement : "",
            tree: tree,
            weights: Desks.validWeights(weights) ? weights : [:],
            // A `minimised` row from a hub older than 2026-11-11 is left alone: the row is the
            // listing's parked panes.
            order: addresses("order", Desks.maxOrder),
            window: view == "window" && windowAddress.matches(window) ? window : "",
            updated: max(o.optLong("updated"), 0),
            by: JavaText.take(Input.printable(o.optString("by")), Desks.maxBy),
            rev: max(o.optLong("rev"), 0)
        )
    }

    /// A JSON number as a double; nothing for anything else, a boolean and a string of digits included.
    private static func number(_ v: WireValue) -> Double? {
        switch v {
        case let .int(i): return Double(i)
        case let .double(d): return d
        default: return nil
        }
    }

    /// A window address, `host/session/window`.
    private static let windowAddress = Rx("^[a-z0-9-]{1,32}/[A-Za-z0-9._-]{1,64}/[A-Za-z0-9._-]{1,64}$")

    /// The web's tile tree: a number for a leaf, `{kind: h|v, key, children}` for a split; nil for anything else, or a nest deeper than the hub takes.
    private static func treeOf(_ x: WireValue, _ depth: Int = 0) -> WindowLayout.Node? {
        if depth > Desks.maxDepth { return nil }
        switch x {
        case let .int(i):
            guard let index = Int32(exactly: i) else { return nil }
            return .leaf(index: Int(index))
        case let .double(d):
            return d == d.rounded(.down) && d >= 0 && d <= 3 ? .leaf(index: Int(d)) : nil
        case .object:
            let kind = x.optString("kind")
            guard kind == "h" || kind == "v", let kids = x.optArray("children"), kids.count >= 2, kids.count <= Desks.maxPanes else { return nil }
            var children: [WindowLayout.Node] = []
            for k in kids {
                guard let c = treeOf(k, depth + 1) else { return nil }
                children.append(c)
            }
            return .split(horizontal: kind == "h", children: children, key: x.optString("key"))
        default:
            return nil
        }
    }

    /// The desk this client writes: the view without `updated`, `by` and `rev`, the fields the hub sets.
    public static func deskBody(_ d: Desk) -> String {
        var o: [(String, String)] = [("view", quoted(d.view))]
        if d.view == "window" {
            o.append(("window", quoted(d.window)))
        } else if d.view == "list" {
            // Nothing open, the order kept.
            if !d.order.isEmpty { o.append(("order", array(d.order.map(quoted)))) }
            return raw(o)
        } else {
            o.append(("panes", array(d.panes.map(quoted))))
            if !d.arrangement.isEmpty { o.append(("arrangement", quoted(d.arrangement))) }
            if let t = d.tree { o.append(("tree", treeJson(t))) }
            if !d.weights.isEmpty {
                o.append(("weights", raw(d.weights.keys.sorted().map { ($0, array((d.weights[$0] ?? []).map(numeral))) })))
            }
            if !d.order.isEmpty { o.append(("order", array(d.order.map(quoted)))) }
        }
        if !d.focused.isEmpty { o.append(("focused", quoted(d.focused))) }
        return raw(o)
    }

    private static func treeJson(_ n: WindowLayout.Node) -> String {
        switch n {
        case let .leaf(index): return String(index)
        case let .split(horizontal, children, key):
            return raw([("kind", quoted(horizontal ? "h" : "v")), ("key", quoted(key)), ("children", array(children.map(treeJson)))])
        }
    }

    /// A JSON object of fields whose values are JSON already, in their order.
    private static func raw(_ fields: [(String, String)]) -> String {
        "{" + fields.map { quoted($0.0) + ":" + $0.1 }.joined(separator: ",") + "}"
    }

    private static func array(_ items: [String]) -> String { "[" + items.joined(separator: ",") + "]" }

    private static func quoted(_ s: String) -> String { WireValue.quote(s) }

    /// A weight as JSON: a whole number without its fraction, nothing that is not a number.
    private static func numeral(_ d: Double) -> String {
        if !d.isFinite { return "null" }
        if d == d.rounded(.towardZero) && abs(d) < 1e15 { return String(Int64(d)) }
        return String(d)
    }

    public static func error(_ body: String) -> String {
        WireValue.object(of: Data(body.utf8))?.optString("error") ?? ""
    }

    // Input carries this device's label, as a resize does: typing is a command, and the host
    // gives a window back to the client whose command lands in it, at the size that client is
    // showing it at. A hub older than this ignores the field.
    /// `brief`: the wish for a brief answer, for a host that lists it; the field only then, since an older hub refuses it.
    public static func text(_ s: String, client: String? = nil, brief: Bool = false) -> String {
        var o: [(String, WireValue)] = [("text", .string(s))]
        if let client { o.append(("client", .string(client))) }
        if brief { o.append(("brief", .bool(true))) }
        return WireValue.write(o)
    }

    public static func key(_ name: String, client: String? = nil) -> String {
        var o: [(String, WireValue)] = [("key", .string(name))]
        if let client { o.append(("client", .string(client))) }
        return WireValue.write(o)
    }

    public static func choice(_ c: String) -> String { WireValue.write([("choice", .string(c))]) }

    /// The count only above one, so a single notch is the body an older hub knows.
    public static func mouse(_ button: String, x: Int, y: Int, count: Int = 1, client: String? = nil) -> String {
        var m: [(String, String)] = [("button", quoted(button)), ("x", String(x)), ("y", String(y))]
        if count > 1 { m.append(("count", String(count))) }
        var o: [(String, String)] = [("mouse", raw(m))]
        if let client { o.append(("client", quoted(client))) }
        return raw(o)
    }

    /// A resize: the pane alone, or its whole window, with the pane zoomed over its siblings or
    /// laid out as `layout` says. `move` goes only with a layout, and only where the caller found
    /// the host lists it: a hub that does not know the field refuses the whole request.
    public static func size(_ cols: Int, rows: Int, window: Bool = false, zoom: Bool = false, layout: String? = nil,
                            client: String? = nil, move: Bool = false) -> String {
        var o: [(String, WireValue)] = [("cols", .int(Int64(cols))), ("rows", .int(Int64(rows)))]
        if window {
            o.append(("scope", .string("window")))
            if zoom { o.append(("zoom", .bool(true))) }
            if let layout {
                o.append(("layout", .string(layout)))
                if move { o.append(("move", .bool(true))) }
            }
        }
        if let client, !client.isEmpty { o.append(("client", .string(client))) }
        return WireValue.write(o)
    }

    /// The pinned colours: a key the hub would keep and a value that is one of the table's names
    /// or `none`; anything else is dropped, and no more entries than the hub holds are kept.
    public static func colours(_ body: String) throws -> ColourMap {
        let o = try parse(body)
        var out: [String: String] = [:]
        let m = o.optObject("colours") ?? [:]
        for k in m.keys.sorted() {
            if out.count >= Colours.maxEntries { break }
            guard case let .string(v)? = m[k] else { continue }
            if Colours.validPath(k) && (v == Colours.none || Colours.names.contains(v)) { out[k] = v }
        }
        return ColourMap(colours: out, rev: max(o.optLong("rev"), 0))
    }

    public static func fitAuto() -> String { WireValue.write([("fit", .string("auto"))]) }

    /// The window laid out as `layout` at the size it has.
    public static func arrange(_ layout: String) -> String { WireValue.write([("scope", .string("window")), ("layout", .string(layout))]) }

    public static func direction(_ d: String) -> String { WireValue.write([("direction", .string(d))]) }

    public static func name(_ n: String) -> String { WireValue.write([("name", .string(n))]) }

    public static func alias(_ a: String) -> String { WireValue.write([("alias", .string(a))]) }

    /// Parks the pane for later, or wakes it.
    public static func later(_ on: Bool) -> String { WireValue.write([("later", .bool(on))]) }

    /// The pane an answer carries, after a resize, a split or a new session, and the window's panes when it lists them.
    public static func resized(_ body: String) throws -> Resized {
        let o = try parse(body)
        return Resized(pane: pane(try object(o, "pane")), panes: try list(o["panes"]) { pane($0) },
                       layoutDropped: o.optBoolean("layout_dropped"), held: o.optBoolean("held"))
    }

    private static func pane(_ o: WireValue) -> Pane {
        var attention: Attention?
        if let a = sub(o, "attention") {
            attention = Attention(kind: a.optString("kind"), at: a.optLong("at"), text: Input.printable(a.optString("text")), choices: choices(a))
        }
        var mail: Mail?
        if let m = sub(o, "mail"), m.optInt("unread") > 0 { mail = Mail(unread: m.optInt("unread"), at: m.optLong("at")) }
        var cwd: String? = o.optString("cwd")
        if let c = cwd, c.isEmpty || c.utf16.count > Names.maxPath || c.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) { cwd = nil }
        var sizedBy: SizedBy?
        if let s = sub(o, "sized_by") {
            sizedBy = SizedBy(token: JavaText.take(Input.printable(s.optString("token")), 64),
                              client: JavaText.take(Input.printable(s.optString("client")), Label.max),
                              at: max(s.optLong("at"), 0), mine: s.optBoolean("mine"))
        }
        return Pane(
            host: o.optString("host"),
            address: o.optString("address"),
            session: o.optString("session"),
            windowIndex: o.optInt("window_index"),
            window: o.optString("window"),
            paneIndex: o.optInt("pane_index"),
            paneId: Follow.id(o.optString("pane_id")),
            width: o.optInt("width"),
            height: o.optInt("height"),
            title: Input.printable(o.optString("title")),
            command: Input.printable(o.optString("command")),
            mode: o.optString("mode"),
            alias: o.optString("alias"),
            activity: o.optLong("activity"),
            attention: attention,
            mouse: o["mouse"] != nil ? o.optBoolean("mouse") : nil,
            cursorX: max(o.optInt("cursor_x"), 0),
            cursorY: max(o.optInt("cursor_y"), 0),
            windowLayout: JavaText.take(o.optString("window_layout"), WindowLayout.maxBytes),
            talk: talk(o.optArray("talk")),
            mail: mail,
            cwd: cwd,
            later: o.optBoolean("later"),
            laterAt: max(o.optLong("later_at"), 0),
            shared: max(o.optInt("shared"), 0),
            last: o.optBoolean("last"),
            sizedBy: sizedBy,
            doneAt: max(o.optLong("done_at"), 0)
        )
    }

    /// A directory's entries by name and kind; a name a shell could not take whole is dropped, as the agent drops it.
    public static func listing(_ body: String) throws -> Listing {
        let o = try parse(body)
        let entries: [Entry?] = try list(o["entries"]) {
            let name = $0.optString("name")
            let kind = $0.optString("kind")
            if name.isEmpty || name.utf8.count > Names.maxName || name.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) { return nil }
            return Entry(name: name, kind: Names.kinds.contains(kind) ? kind : "other")
        }
        return Listing(path: JavaText.take(o.optString("path"), Names.maxPath),
                       entries: Array(entries.compactMap { $0 }.prefix(Names.maxEntries)),
                       truncated: o.optBoolean("truncated"))
    }

    /// The pane's talk partners: only addresses the protocol spells and ways it names, `Groups.maxPartners` at most.
    private static func talk(_ arr: [WireValue]?) -> [Talk] {
        guard let arr else { return [] }
        var out: [Talk] = []
        for t in arr {
            if out.count >= Groups.maxPartners { break }
            guard case .object = t else { continue }
            let address = t.optString("address")
            let way = t.optString("way")
            if !Address.valid(address) || !Groups.ways.contains(way) { continue }
            out.append(Talk(address: address, paneId: JavaText.take(t.optString("pane_id"), 16), at: t.optLong("at"), way: way))
        }
        return out
    }

    /// What every reader throws for a document that is not what the hub's protocol says.
    private static let bad = ApiError(status: 200, code: "bad_answer")

    /// The object under `key`; a bad answer when there is none.
    private static func object(_ o: WireValue, _ key: String) throws -> WireValue {
        guard let v = sub(o, key) else { throw bad }
        return v
    }

    /// The object under `key`, when it is one.
    private static func sub(_ o: WireValue, _ key: String) -> WireValue? {
        guard let v = o[key], case .object = v else { return nil }
        return v
    }

    /// Every element of an array of objects; none for no array, a bad answer for an element that is no object.
    private static func list<T>(_ v: WireValue?, _ item: (WireValue) throws -> T) throws -> [T] {
        guard case let .array(arr)? = v else { return [] }
        var out: [T] = []
        out.reserveCapacity(arr.count)
        for e in arr {
            guard case .object = e else { throw bad }
            out.append(try item(e))
        }
        return out
    }

    private static func parse(_ body: String) throws -> WireValue {
        guard let o = WireValue.object(of: Data(body.utf8)) else { throw bad }
        return o
    }
}
