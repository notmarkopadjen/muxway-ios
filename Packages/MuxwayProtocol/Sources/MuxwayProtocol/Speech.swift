import Foundation

/// What the ear says: the lines for the panes that started to wait since the last board, whether
/// anything may be said at all and through what, and the bounded queue the lines wait in. Pure,
/// so the phone's speech engine gets nothing this did not bound and filter.
public enum Speech {
    public static let maxName = 40
    public static let maxText = 200

    /// The most panes one board names; the rest are counted.
    public static let maxNew = 4

    /// The most lines that wait to be said.
    public static let maxQueue = 8

    /// A line this old when its turn comes is no longer news.
    public static let staleMs: Int64 = 60_000

    /// The kinds a pane waits with, in the order the settings list them.
    public static let kinds: [String] = ["question", "permission", "done", "idle"]
    public static let defaultKinds: Set<String> = ["question", "permission", "done"]

    /// The kinds from their stored form: known ones only.
    public static func kinds(_ stored: String?) -> Set<String> {
        guard let stored else { return defaultKinds }
        let known: [String] = Speech.kinds
        return Set(stored.split(separator: ",", omittingEmptySubsequences: false).map(String.init).filter { known.contains($0) })
    }

    public static func store(_ kinds: Set<String>) -> String {
        let known: [String] = Speech.kinds
        return known.filter { kinds.contains($0) }.joined(separator: ",")
    }

    /// What was last seen of a waiting pane: said once per kind and time, as it is posted once.
    public struct Seen: Equatable, Hashable, Sendable {
        public var kind: String
        public var at: Int64
        public init(kind: String, at: Int64) { self.kind = kind; self.at = at }
    }

    public struct Turn: Equatable, Hashable, Sendable {
        public var lines: [String]
        public var seen: [String: Seen]
        public init(lines: [String], seen: [String: Seen]) { self.lines = lines; self.seen = seen }
    }

    /// The lines for `board` after `seen`. A pane whose kind is not in `kinds` is seen and not
    /// said; a parked one neither. Rows that `first` names come from a hub's first listing: they
    /// are counted in one line, not read out one by one. `withText` says whether the notice's
    /// text may be said (see `gate`); the board must have been ranked with its text for that.
    public static func next(_ seen: [String: Seen], board: Board, kinds: Set<String>, withText: Bool, first: (String) -> Bool = { _ in false }) -> Turn {
        var now: [String: Seen] = [:]
        var fresh: [Row] = []
        var counted = 0
        for r in board.rows {
            if r.state != Board.waiting || r.later { continue }
            let s = Seen(kind: r.kind, at: r.at)
            now[r.address] = s
            if seen[r.address] == s || !kinds.contains(r.kind) { continue }
            if first(r.address) { counted += 1 } else { fresh.append(r) }
        }
        var lines: [String] = []
        if counted > 0 { lines.append(counted == 1 ? "One pane waits." : "\(number(counted)) panes wait.") }
        // The longest wait first, and of two as long the one the board lists first.
        let said = fresh.enumerated().sorted { a, b in a.element.at != b.element.at ? a.element.at < b.element.at : a.offset < b.offset }
            .prefix(maxNew).map { $0.element }
        for r in said { lines.append(line(r, withText: withText)) }
        let more = fresh.count - said.count
        if more > 0 { lines.append(more == 1 ? "And one more waits." : "And \(number(more).lowercased()) more wait.") }
        return Turn(lines: lines, seen: now)
    }

    /// One pane's line: its name, what it wants, the text and a question's choices.
    public static func line(_ row: Row, withText: Bool) -> String {
        let plainName = plain(row.name, max: maxName)
        let name = plainName.isEmpty ? "A pane" : plainName
        let text = withText ? sentence(plain(row.text, max: maxText)) : ""
        switch row.kind {
        case "question":
            let choices = Input.choices(row.choices).map { plain($0, max: Input.maxChoice) }.filter { !$0.isEmpty }
            let head = text.isEmpty ? "\(name) asks a question." : "\(name) asks: \(text)"
            return choices.count < 2 ? head : "\(head) \(options(choices))"
        case "permission": return text.isEmpty ? "\(name) wants a permission." : "\(name) wants a permission: \(text)"
        case "done": return text.isEmpty ? "\(name) is done." : "\(name) is done. \(text)"
        case "idle": return "\(name) is idle."
        default: return "\(name) waits."
        }
    }

    /// "Yes, or no."
    private static func options(_ c: [String]) -> String {
        let all = c.dropLast().joined(separator: ", ") + ", or " + (c.last ?? "") + "."
        let s = all.unicodeScalars
        guard let head = s.first else { return all }
        return String(head).uppercased() + String(String.UnicodeScalarView(s.dropFirst()))
    }

    private static func sentence(_ s: String) -> String {
        guard let last = s.unicodeScalars.last else { return s }
        return last == "." || last == "?" || last == "!" ? s : "\(s)."
    }

    private static let words = ["Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten", "Eleven", "Twelve"]

    private static func number(_ n: Int) -> String { words.indices.contains(n) ? words[n] : String(n) }

    private static let kept = Set(".,?!':;-()%+".unicodeScalars)

    /// A letter or a digit of the basic plane, which is what the other clients keep.
    private static func letterOrDigit(_ c: Unicode.Scalar) -> Bool {
        if c.value > 0xffff { return false }
        switch c.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber: return true
        default: return false
        }
    }

    /// Text an engine reads as words: printable, letters, digits and plain punctuation kept, all
    /// else a space (markup, box drawing, paths' slashes, marks that turn the reading direction),
    /// runs of spaces one, cut to `max`.
    public static func plain(_ s: String, max: Int) -> String {
        let limit = Swift.max(max, 0)
        let cut = limit > Int.max / 8 ? Int.max : limit * 8
        var out = String.UnicodeScalarView()
        var space = true
        for c in Input.printable(String(String.UnicodeScalarView(s.unicodeScalars.prefix(cut)))).unicodeScalars {
            if letterOrDigit(c) || kept.contains(c) {
                out.append(c)
                space = false
            } else if !space {
                out.append(" ")
                space = true
            }
        }
        return String(String.UnicodeScalarView(out.prefix(limit))).trimmingCharacters(in: CharacterSet(charactersIn: " "))
    }

    public enum Out: Sendable { case headset, loud }

    /// Through what a line may be said, or why not.
    public struct Gate: Equatable, Hashable, Sendable {
        public var out: Out?
        public var why: String
        public init(out: Out?, why: String = "") { self.out = out; self.why = why }
    }

    /// Whether the ear may speak now: with a `voice` on the device, never during a `call`, into
    /// a `headset` when one is the output, else on the loudspeaker only when the owner allowed it
    /// (`loud`) and the phone is not `silent`.
    public static func gate(_ voice: Bool, call: Bool, headset: Bool, loud: Bool, silent: Bool) -> Gate {
        if !voice { return Gate(out: nil, why: noVoice) }
        if call { return Gate(out: nil, why: "a call is on") }
        if headset { return Gate(out: .headset) }
        if !loud { return Gate(out: nil, why: "no headset") }
        if silent { return Gate(out: nil, why: "the phone is silent") }
        return Gate(out: .loud)
    }

    public static let noVoice = "no voice on this phone that speaks without a network"

    /// The notice's text is the lock screen's problem aloud: on the loudspeaker only with the notification-text setting.
    public static func withText(_ out: Out, notifyText: Bool) -> Bool { out == .headset || notifyText }

    /// The lines that wait to be said: `maxQueue` at most, the newest dropped when full, a stale one skipped.
    public final class Queue: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [(line: String, at: Int64)] = []

        public init() {}

        public func add(_ new: [String], now: Int64) {
            lock.lock(); defer { lock.unlock() }
            for l in new where lines.count < maxQueue { lines.append((l, now)) }
        }

        /// The next line that is still news, or nil.
        public func take(_ now: Int64) -> String? {
            lock.lock(); defer { lock.unlock() }
            while !lines.isEmpty {
                let (line, at) = lines.removeFirst()
                let (age, over) = now.subtractingReportingOverflow(at)
                if !over && age <= staleMs { return line }
            }
            return nil
        }

        public func clear() {
            lock.lock(); defer { lock.unlock() }
            lines.removeAll()
        }

        public var size: Int {
            lock.lock(); defer { lock.unlock() }
            return lines.count
        }
    }
}
