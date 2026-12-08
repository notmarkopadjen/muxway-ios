import Foundation

/// One pane as a glanceable client shows it: `address` is its key (see `Keys`); `state` is one of
/// `Board.quiet`, `Board.working`, `Board.waiting`; `mail` is the unread mail its process holds;
/// `later` says the owner parked it, a quiet row with the mark.
public struct Row: Equatable, Hashable, Sendable {
    public var address: String
    public var name: String
    public var state: Int
    public var kind: String
    public var at: Int64
    public var text: String
    public var choices: [String]
    public var mail: Int
    public var later: Bool

    public init(address: String, name: String, state: Int, kind: String, at: Int64, text: String, choices: [String] = [], mail: Int = 0, later: Bool = false) {
        self.address = address; self.name = name; self.state = state; self.kind = kind; self.at = at
        self.text = text; self.choices = choices; self.mail = mail; self.later = later
    }

    /// The name with its mail count after it, as the board and the pane screen show it.
    public var named: String { mail > 0 ? "\(name) ✉ \(mail)" : name }

    public var status: Lens.Status {
        if later { return .later }
        if state == Board.waiting { return .waiting }
        if state == Board.working { return .working }
        return .quiet
    }

    public var glyph: String? { Lens.glyph(status, kind.isEmpty ? nil : kind) }
    public var word: String? { Lens.word(status, kind.isEmpty ? nil : kind) }
}

/// What the watch shows: every pane the phone lists, ranked by how much it needs its owner.
/// Waiting panes come first, the one that has waited longest at the top, then working, then
/// quiet. `at` is when the phone computed it; `live` is false when the phone stopped on purpose.
/// The phone serialises it as JSON for the watch, and the watch reads it defensively.
public struct Board: Equatable, Hashable, Sendable {
    public var rows: [Row]
    public var at: Int64
    public var live: Bool

    public init(rows: [Row], at: Int64, live: Bool) { self.rows = rows; self.at = at; self.live = live }

    public var waiting: Int { rows.filter { $0.state == Board.waiting }.count }
    public var working: Int { rows.filter { $0.state == Board.working }.count }

    /// Rows for a display with `n` lines: all of them, or `n`-1 and room for the overflow count.
    public func shown(_ n: Int) -> [Row] { rows.count <= n ? rows : Array(rows.prefix(max(n - 1, 0))) }

    /// How many panes a display with `n` lines leaves out.
    public func hidden(_ n: Int) -> Int { rows.count - shown(n).count }

    /// Older than ten minutes, or the phone said it stopped: the display must not look current.
    public func stale(_ now: Int64) -> Bool {
        if !live { return true }
        // The clocks are the phone's own, but the board came over a wire: no arithmetic that can trap.
        let (age, over) = now.subtractingReportingOverflow(at)
        if over || age > Board.staleSeconds { return true }
        let (limit, past) = now.addingReportingOverflow(60)
        return !past && at > limit
    }

    public func json() -> String {
        var arr: [[String: Any]] = []
        arr.reserveCapacity(rows.count)
        for r in rows {
            var o: [String: Any] = ["address": r.address, "name": r.name, "state": r.state, "kind": r.kind, "at": r.at, "text": r.text]
            if !r.choices.isEmpty { o["choices"] = r.choices }
            if r.mail > 0 { o["mail"] = r.mail }
            if r.later { o["later"] = true }
            arr.append(o)
        }
        let doc: [String: Any] = ["v": 1, "at": at, "live": live, "rows": arr]
        guard let data = try? JSONSerialization.data(withJSONObject: doc, options: [.sortedKeys, .withoutEscapingSlashes]),
              let s = String(data: data, encoding: .utf8) else { return "{\"at\":0,\"live\":false,\"rows\":[],\"v\":1}" }
        return s
    }

    public static let quiet = 0
    public static let working = 1
    public static let waiting = 2

    public static let staleSeconds: Int64 = 600

    /// The most rows any display asks for; more panes than this are counted, not listed.
    public static let maxRows = 64

    /// A mail count past this would not fit a row.
    public static let maxMail = 9999

    public static let empty = Board(rows: [], at: 0, live: false)

    /// Ranks `panes`; `status` is the lens on the phone, `withText` whether notification text travels.
    public static func rank(_ panes: [Pane], at: Int64, withText: Bool, status: (Pane) -> Lens.Status) -> Board {
        let rows = panes.map { p -> Row in
            let s = status(p)
            let a = p.attention
            let state: Int
            switch s {
            case .waiting: state = waiting
            case .working: state = working
            case .done, .quiet, .later: state = quiet
            }
            return Row(
                address: p.key,
                name: p.tab,
                state: state,
                kind: s == .waiting ? a?.kind ?? "" : "",
                at: a?.at ?? 0,
                text: withText && s == .waiting ? a?.text ?? "" : "",
                choices: s == .waiting ? a?.choices ?? [] : [],
                mail: min(max(p.mail?.unread ?? 0, 0), maxMail),
                later: s == .later
            )
        }
        // A stable sort: rows that compare equal keep the listing's order.
        let sorted = rows.enumerated().sorted { l, r in
            let a = l.element, b = r.element
            if a.state != b.state { return a.state > b.state }
            let aAt = a.state == waiting ? a.at : 0, bAt = b.state == waiting ? b.at : 0
            if aAt != bAt { return aAt < bAt }
            if a.address != b.address { return a.address.utf16.lexicographicallyPrecedes(b.address.utf16) }
            return l.offset < r.offset
        }.map { $0.element }
        return Board(rows: Array(sorted.prefix(maxRows)), at: at, live: true)
    }

    /// The phone's JSON; anything that does not fit is dropped, a broken document is `empty`.
    public static func parse(_ json: String?) -> Board {
        guard let json, json.utf16.count <= 1 << 20, let data = json.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] else { return empty }
        let arr = o["rows"] as? [Any] ?? []
        var rows: [Row] = []
        for item in arr.prefix(maxRows) {
            guard let r = item as? [String: Any] else { continue }
            let address = clean(string(r["address"]))
            if !Keys.valid(address) { continue }
            rows.append(Row(
                address: address,
                name: clean(string(r["name"])),
                state: Int(min(max(long(r["state"]), Int64(quiet)), Int64(waiting))),
                kind: clean(string(r["kind"])),
                at: long(r["at"]),
                text: clean(string(r["text"])),
                choices: choices(r["choices"] as? [Any]),
                mail: Int(min(max(long(r["mail"]), 0), Int64(maxMail))),
                later: bool(r["later"])
            ))
        }
        return Board(rows: rows, at: long(o["at"]), live: bool(o["live"]))
    }

    private static func clean(_ s: String) -> String { String(String.UnicodeScalarView(Input.printable(s).unicodeScalars.prefix(200))) }

    /// A question's choices, within what the hub allows, else none.
    private static func choices(_ arr: [Any]?) -> [String] {
        guard let arr, arr.count <= Input.maxChoices else { return [] }
        return Input.choices(arr.map { string($0) })
    }

    // The readers below take whatever the document holds at a key: the wrong type is the
    // fallback, never a crash.

    /// A JSON true or false, which Foundation hands over as a number like any other.
    private static func isBool(_ n: NSNumber) -> Bool { String(cString: n.objCType) == "c" }

    /// A string, or a number or boolean as its text; "" for anything else.
    private static func string(_ v: Any?) -> String {
        if let s = v as? String { return s }
        guard let n = v as? NSNumber else { return "" }
        if isBool(n) { return n.boolValue ? "true" : "false" }
        if let i = v as? Int64 { return String(i) }
        return String(n.doubleValue)
    }

    /// A number, or a string that spells one, kept within what an Int64 holds; 0 for anything else.
    private static func long(_ v: Any?) -> Int64 {
        let d: Double
        if let s = v as? String {
            if let i = Int64(s) { return i }
            guard let parsed = Double(s) else { return 0 }
            d = parsed
        } else if let n = v as? NSNumber, !isBool(n) {
            if let i = v as? Int64 { return i }
            d = n.doubleValue
        } else {
            return 0
        }
        if d.isNaN { return 0 }
        if d >= 9.2e18 { return Int64.max }
        if d <= -9.2e18 { return Int64.min }
        return Int64(d)
    }

    /// A JSON boolean, or the string "true" in any case; false for anything else.
    private static func bool(_ v: Any?) -> Bool {
        if let s = v as? String { return s.lowercased() == "true" }
        if let n = v as? NSNumber, isBool(n) { return n.boolValue }
        return false
    }
}
