import Foundation

// PENDING: Json.swift (Json.kt)
// The tests of Input, Label, Changes and Colours check a few of Json's bodies and readers.
// These are those functions and no more, so the tests stand as they are in the other clients;
// the whole of Json replaces this file.

/// The hub's JSON, read defensively: a missing field is a default, a wrong type is an error.
public enum Json {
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

    /// The count only above one, so a single notch is the body an older hub knows.
    public static func mouse(_ button: String, x: Int, y: Int, count: Int = 1, client: String? = nil) -> String {
        var m = "{\"button\":" + WireValue.quote(button) + ",\"x\":\(x),\"y\":\(y)"
        if count > 1 { m += ",\"count\":\(count)" }
        m += "}"
        var out = "{\"mouse\":" + m
        if let client { out += ",\"client\":" + WireValue.quote(client) }
        return out + "}"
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
        for (k, v) in o.optObject("colours") ?? [:] {
            if out.count >= Colours.maxEntries { break }
            guard case let .string(name) = v else { continue }
            if Colours.validPath(k) && (name == Colours.none || Colours.names.contains(name)) { out[k] = name }
        }
        return ColourMap(colours: out, rev: max(o.optLong("rev"), 0))
    }

    public static func changes(_ body: String) throws -> ChangeSet {
        let o = try parse(body)
        var entries: [Change] = []
        for e in o.optArray("entries") ?? [] {
            guard case .object = e else { throw ApiError(status: 200, code: "bad_answer") }
            let path = JavaText.take(Input.printable(e.optString("path")), 1024)
            if path.isEmpty { throw ApiError(status: 200, code: "bad_answer") }
            let kind = e.optString("kind")
            entries.append(Change(path: path, kind: Changes.kinds.contains(kind) ? kind : "modified", staged: e.optBoolean("staged"),
                                  from: JavaText.take(Input.printable(e.optString("from")), 1024)))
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

    private static func parse(_ body: String) throws -> WireValue {
        guard let o = WireValue.object(of: Data(body.utf8)) else { throw ApiError(status: 200, code: "bad_answer") }
        return o
    }
}
