import Foundation

/// What the watch and the phone say to each other about one pane: a request for the tail,
/// a key, a short text or a heard clip to type, a question's answer, the later mark, and the answers. One JSON document per
/// message, read defensively on both ends; anything that does not fit is dropped.
public enum Wire {
    public static let read = "/pane/read"
    public static let key = "/pane/key"
    public static let text = "/pane/text"
    public static let answer = "/pane/answer"
    public static let later = "/pane/later"
    public static let tail = "/pane/tail"
    public static let done = "/pane/done"
    public static let clip = "/clip"
    public static let heard = "/clip/heard"

    public static let maxBytes = 64 * 1024
    public static let tailLines = 40
    public static let maxLines = 60
    /// Characters per line, colour sequences included.
    public static let maxLine = 800
    public static let maxClipBytes = 1 << 20
    public static let maxClipSeconds = 30

    /// Keys the watch may send as keys; letters and digits go as text.
    public static let keys: Set<String> = ["Enter", "Escape", "C-c", "Tab", "BTab", "Up", "Down"]

    public enum Request: Equatable, Hashable, Sendable {
        case read(id: String, address: String, etag: String)
        case key(id: String, address: String, key: String)
        /// `text` as typed or chosen on the watch, or empty with `heard` naming a clip the phone transcribed.
        case text(id: String, address: String, text: String, heard: String, enter: Bool)
        /// One of the fixed answers of the question the pane asked; the phone checks it against its listing.
        case answer(id: String, address: String, choice: String)
        /// Parks the pane for later (`on`) or wakes it; a write the phone checks like an answer.
        case later(id: String, address: String, on: Bool)

        public var id: String {
            switch self {
            case let .read(id, _, _), let .key(id, _, _), let .text(id, _, _, _, _), let .answer(id, _, _), let .later(id, _, _): return id
            }
        }

        public var address: String {
            switch self {
            case let .read(_, address, _), let .key(_, address, _), let .text(_, address, _, _, _), let .answer(_, address, _),
                 let .later(_, address, _): return address
            }
        }
    }

    /// `lines` keep their colour sequences; `command` is the pane's program, for the lens.
    public struct Tail: Equatable, Hashable, Sendable {
        public var id: String
        public var address: String
        public var etag: String
        public var lines: [String]?
        public var writable: Bool
        public var transcriber: Bool
        public var error: String
        public var command: String
        public init(id: String, address: String, etag: String, lines: [String]?, writable: Bool, transcriber: Bool, error: String = "", command: String = "") {
            self.id = id; self.address = address; self.etag = etag; self.lines = lines; self.writable = writable
            self.transcriber = transcriber; self.error = error; self.command = command
        }
    }

    public struct Done: Equatable, Hashable, Sendable {
        public var id: String
        public var ok: Bool
        public var error: String
        public init(id: String, ok: Bool, error: String = "") { self.id = id; self.ok = ok; self.error = error }
    }

    public struct Heard: Equatable, Hashable, Sendable {
        public var id: String
        public var text: String
        public var error: String
        public init(id: String, text: String, error: String = "") { self.id = id; self.text = text; self.error = error }
    }

    public static func request(_ path: String, bytes: Data) -> Request? {
        guard let o = obj(bytes) else { return nil }
        let id = short(o, "id")
        let address = o.optString("address")
        if id.isEmpty || !Keys.valid(address) { return nil }
        switch path {
        case read: return .read(id: id, address: address, etag: short(o, "etag"))
        case key: return .key(id: id, address: address, key: short(o, "key"))
        case text:
            return .text(id: id, address: address, text: JavaText.take(Input.typed(o.optString("text")), Input.maxTextBytes),
                         heard: short(o, "heard"), enter: o.optBoolean("enter"))
        case answer: return .answer(id: id, address: address, choice: JavaText.take(short(o, "choice"), Input.maxChoice))
        case later: return .later(id: id, address: address, on: o.optBoolean("later"))
        default: return nil
        }
    }

    public static func tail(_ bytes: Data) -> Tail? {
        guard let o = obj(bytes) else { return nil }
        let id = short(o, "id")
        let address = o.optString("address")
        if id.isEmpty || !Keys.valid(address) { return nil }
        let lines = o.optArray("lines").map { a in
            a.suffix(maxLines).map { line in
                JavaText.take(JavaText.string(Ansi.keep(line.string, links: false).unicodeScalars.filter { $0 != "\n" }), maxLine)
            }
        }
        return Tail(id: id, address: address, etag: short(o, "etag"), lines: lines, writable: o.optBoolean("writable"),
                    transcriber: o.optBoolean("transcriber"), error: short(o, "error"), command: JavaText.take(short(o, "command"), 64))
    }

    public static func done(_ bytes: Data) -> Done? {
        guard let o = obj(bytes) else { return nil }
        let id = short(o, "id")
        if id.isEmpty { return nil }
        return Done(id: id, ok: o.optBoolean("ok"), error: short(o, "error"))
    }

    public static func heard(_ bytes: Data) -> Heard? {
        guard let o = obj(bytes) else { return nil }
        let id = short(o, "id")
        if id.isEmpty { return nil }
        return Heard(id: id, text: JavaText.take(Input.typed(o.optString("text")), Input.maxTextBytes), error: short(o, "error"))
    }

    public static func read(_ id: String, address: String, etag: String) -> Data {
        bytes([("id", .string(id)), ("address", .string(address)), ("etag", .string(etag))])
    }

    public static func key(_ id: String, address: String, key: String) -> Data {
        bytes([("id", .string(id)), ("address", .string(address)), ("key", .string(key))])
    }

    public static func text(_ id: String, address: String, text: String, enter: Bool) -> Data {
        bytes([("id", .string(id)), ("address", .string(address)), ("text", .string(text)), ("enter", .bool(enter))])
    }

    public static func answer(_ id: String, address: String, choice: String) -> Data {
        bytes([("id", .string(id)), ("address", .string(address)), ("choice", .string(choice))])
    }

    public static func later(_ id: String, address: String, on: Bool) -> Data {
        bytes([("id", .string(id)), ("address", .string(address)), ("later", .bool(on))])
    }

    public static func heardText(_ id: String, address: String, heard: String, enter: Bool) -> Data {
        bytes([("id", .string(id)), ("address", .string(address)), ("heard", .string(heard)), ("enter", .bool(enter))])
    }

    public static func tail(_ t: Tail) -> Data {
        var o: [(String, WireValue)] = [
            ("id", .string(t.id)), ("address", .string(t.address)), ("etag", .string(t.etag)), ("writable", .bool(t.writable)),
            ("transcriber", .bool(t.transcriber)), ("command", .string(t.command)),
        ]
        if let lines = t.lines { o.append(("lines", .array(lines.suffix(maxLines).map { .string(JavaText.take($0, maxLine)) }))) }
        if !t.error.isEmpty { o.append(("error", .string(t.error))) }
        return bytes(o)
    }

    public static func done(_ d: Done) -> Data {
        var o: [(String, WireValue)] = [("id", .string(d.id)), ("ok", .bool(d.ok))]
        if !d.error.isEmpty { o.append(("error", .string(d.error))) }
        return bytes(o)
    }

    public static func heard(_ h: Heard) -> Data {
        var o: [(String, WireValue)] = [("id", .string(h.id)), ("text", .string(h.text))]
        if !h.error.isEmpty { o.append(("error", .string(h.error))) }
        return bytes(o)
    }

    /// The pane's content as the watch shows it: the last `tailLines` lines, colour kept.
    public static func lines(_ content: String) -> [String] {
        var kept = Array(Ansi.keep(content).unicodeScalars)
        while kept.last == "\n" { kept.removeLast() }
        let all = kept.split(separator: "\n", omittingEmptySubsequences: false)
        return all.suffix(tailLines).map { JavaText.take(JavaText.string($0), maxLine) }
    }

    private static func obj(_ bytes: Data) -> WireValue? {
        if bytes.isEmpty || bytes.count > maxBytes { return nil }
        return WireValue.object(of: bytes)
    }

    private static func short(_ o: WireValue, _ key: String) -> String { JavaText.take(Input.printable(o.optString(key)), 200) }

    private static func bytes(_ fields: [(String, WireValue)]) -> Data { Data(WireValue.write(fields).utf8) }
}

/// A JSON value, read without trust: a field that is missing or of another type is a default,
/// never a throw. Written with its fields in the order given.
indirect enum WireValue: Decodable, Equatable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([WireValue])
    case object([String: WireValue])

    private struct Name: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    init(from decoder: Decoder) throws {
        if let o = try? decoder.container(keyedBy: Name.self) {
            var out: [String: WireValue] = [:]
            for k in o.allKeys { out[k.stringValue] = try o.decode(WireValue.self, forKey: k) }
            self = .object(out)
            return
        }
        if var a = try? decoder.unkeyedContainer() {
            var out: [WireValue] = []
            while !a.isAtEnd { out.append(try a.decode(WireValue.self)) }
            self = .array(out)
            return
        }
        let v = try decoder.singleValueContainer()
        if v.decodeNil() {
            self = .null
        } else if let b = try? v.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? v.decode(Int64.self) {
            self = .int(i)
        } else if let d = try? v.decode(Double.self) {
            self = .double(d)
        } else {
            self = .string(try v.decode(String.self))
        }
    }

    /// The document when it is a JSON object, else nil.
    static func object(of bytes: Data) -> WireValue? {
        guard let v = try? JSONDecoder().decode(WireValue.self, from: bytes), case .object = v else { return nil }
        return v
    }

    subscript(key: String) -> WireValue? {
        if case let .object(o) = self { return o[key] }
        return nil
    }

    /// The value as text: a string as it is, a number or a boolean as written, nothing for null.
    var string: String {
        switch self {
        case .null: return ""
        case let .bool(b): return b ? "true" : "false"
        case let .int(i): return String(i)
        case let .double(d): return String(d)
        case let .string(s): return s
        case .array, .object: return WireValue.render(self)
        }
    }

    func optString(_ key: String) -> String { self[key]?.string ?? "" }

    func optBoolean(_ key: String) -> Bool {
        switch self[key] {
        case let .bool(b): return b
        case let .string(s): return s.lowercased() == "true"
        default: return false
        }
    }

    func optLong(_ key: String) -> Int64 {
        switch self[key] {
        case let .int(i): return i
        case let .double(d): return WireValue.whole(d)
        case let .string(s): return Int64(s) ?? Double(s).map(WireValue.whole) ?? 0
        default: return 0
        }
    }

    func optInt(_ key: String) -> Int { Int(truncatingIfNeeded: Int32(truncatingIfNeeded: optLong(key))) }

    func optArray(_ key: String) -> [WireValue]? {
        if case let .array(a) = self[key] { return a }
        return nil
    }

    func optObject(_ key: String) -> [String: WireValue]? {
        if case let .object(o) = self[key] { return o }
        return nil
    }

    private static func whole(_ d: Double) -> Int64 {
        if d.isNaN { return 0 }
        if d >= 9.2e18 { return Int64.max }
        if d <= -9.2e18 { return Int64.min }
        return Int64(d)
    }

    /// A JSON object of `fields`, in their order.
    static func write(_ fields: [(String, WireValue)]) -> String {
        "{" + fields.map { quote($0.0) + ":" + render($0.1) }.joined(separator: ",") + "}"
    }

    static func render(_ v: WireValue) -> String {
        switch v {
        case .null: return "null"
        case let .bool(b): return b ? "true" : "false"
        case let .int(i): return String(i)
        case let .double(d): return d.isFinite ? String(d) : "null"
        case let .string(s): return quote(s)
        case let .array(a): return "[" + a.map(render).joined(separator: ",") + "]"
        case let .object(o): return write(o.keys.sorted().map { ($0, o[$0] ?? .null) })
        }
    }

    static func quote(_ s: String) -> String {
        var out = "\""
        for c in s.unicodeScalars {
            switch c {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if c.value < 0x20 || c.value == 0x2028 || c.value == 0x2029 {
                    let hex = String(c.value, radix: 16)
                    out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    out.unicodeScalars.append(c)
                }
            }
        }
        return out + "\""
    }
}
