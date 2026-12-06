import Foundation

/// Claude Code ends its screen with chrome: the summary of the last turn, notices on the
/// right, a rule that may carry the session name, the input box, a rule and a footer. On a
/// small screen only the conversation is wanted, so this names the rows to keep, by index,
/// as the feature-phone and glasses clients do; the caller keeps the colours.
public enum ClaudeLens {
    private static let marks = Set("✻✽✶✢✦✧·*".unicodeScalars)

    /// Rows of the transcript, and the input box rows pinned under it when someone typed into it.
    public struct Shaped: Equatable, Hashable, Sendable {
        public var body: [Int]
        public var pinned: [Int]
        public init(body: [Int], pinned: [Int]) { self.body = body; self.pinned = pinned }
    }

    /// One of Claude's numbered choices as the screen shows it.
    public struct Choice: Equatable, Hashable, Sendable {
        public var digit: Character
        public var label: String
        public var marked: Bool
        public init(digit: Character, label: String, marked: Bool) { self.digit = digit; self.label = label; self.marked = marked }
    }

    public static func runs(_ command: String) -> Bool { command == "claude" }

    /// Nil when `rows` are not Claude Code's screen. Forced, the lens does its best with any
    /// rows and answers nil only when there is nothing to hide.
    public static func shape(_ rows: [String], forced: Bool) -> Shaped? {
        var below = -1
        var above = -1
        var i = rows.count - 1
        while i >= 0 && above < 0 {
            // The bottom rule is clean; the one above it may carry the session name.
            if rule(rows[i], loose: below >= 0) {
                if below < 0 { below = i } else { above = i }
            }
            i -= 1
        }
        if above < 0 { return forced ? prompt(rows) : nil }
        let first = chrome(rows, at: above)
        let pinned = empty(rows, from: above + 1, to: below) ? [] : Array((above + 1)..<below)
        return Shaped(body: transcript(rows, first: first), pinned: pinned)
    }

    /// Without rules, the last prompt row near the bottom is the box and what follows it is footer.
    private static func prompt(_ rows: [String]) -> Shaped? {
        var box = -1
        var i = rows.count - 1
        while i >= 0 && i >= rows.count - 8 && box < 0 {
            if starts(rows[i], "❯") || starts(rows[i], "> ") || rows[i] == ">" { box = i }
            i -= 1
        }
        if box < 0 { return nil }
        let first = chrome(rows, at: box)
        return Shaped(body: transcript(rows, first: first), pinned: empty(rows, from: box, to: box + 1) ? [] : [box])
    }

    /// Where the chrome starts above row `at`: blank rows and right-aligned notices, then the summary of the last turn.
    private static func chrome(_ rows: [String], at: Int) -> Int {
        var first = at
        while first > 0 && (rows[first - 1].isEmpty || starts(rows[first - 1], "        ")) { first -= 1 }
        if first > 0 && summary(rows[first - 1]) { first -= 1 }
        return first
    }

    /// The rows before the chrome, without the blank rows Claude fills a tall terminal with.
    private static func transcript(_ rows: [String], first: Int) -> [Int] {
        var end = first
        while end > 0 && rows[end - 1].isEmpty { end -= 1 }
        return Array(0..<end)
    }

    /// True when the box rows hold nothing but the prompt mark, or Claude's own hint (Try "...").
    private static func empty(_ rows: [String], from: Int, to: Int) -> Bool {
        var i = from
        while i < to {
            var r = rows[i].trimmingCharacters(in: .whitespacesAndNewlines)
            if starts(r, "❯") || starts(r, ">") {
                r = String(String.UnicodeScalarView(r.unicodeScalars.dropFirst())).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !r.isEmpty && !(i == from && starts(r, "Try \"")) { return false }
            i += 1
        }
        return true
    }

    /// Whether `s` begins with `prefix`, scalar by scalar.
    private static func starts(_ s: String, _ prefix: String) -> Bool { s.unicodeScalars.starts(with: prefix.unicodeScalars) }

    private static func digit(_ c: Unicode.Scalar) -> Bool { c.properties.generalCategory == .decimalNumber }

    /// The summary of the last turn: a spinner mark, then a duration such as 58s or 5m 27s.
    public static func summary(_ text: String) -> Bool {
        let s = Array(text.unicodeScalars)
        if s.count < 3 || s[1] != " " || !marks.contains(s[0]) { return false }
        var i = 2
        while i < s.count {
            if digit(s[i]) {
                var j = i
                while j < s.count && digit(s[j]) { j += 1 }
                if j < s.count && (s[j] == "s" || s[j] == "m") && (j + 1 == s.count || !s[j + 1].properties.isLowercase) { return true }
                i = j
            }
            i += 1
        }
        return false
    }

    /// A row of horizontal lines: three or more line characters, or twenty dashes once the hub
    /// spelt them in ASCII. Loose, text up to half as long as the line is allowed, which is
    /// how Claude writes the session name into its top rule.
    public static func rule(_ s: String, loose: Bool = false) -> Bool {
        var lines = 0
        var dashes = 0
        var other = 0
        for c in s.unicodeScalars {
            if c == "─" || c == "━" || c == "═" {
                lines += 1
            } else if c == "-" || c == "=" {
                dashes += 1
            } else if c != " " {
                other += 1
            }
        }
        if other > 0 && (!loose || other * 2 > lines + dashes) { return false }
        return lines >= 3 || (lines == 0 && dashes >= 20)
    }

    /// Claude's numbered choices on the screen: the last run of rows `1. …` up to `9. …`
    /// among the final `within` rows, two or more, the one marked `❯` first. Labels are cut.
    public static func choices(_ rows: [String], within: Int = 20) -> [Choice] {
        let start = within >= rows.count ? 0 : rows.count - max(within, 0)
        var i = rows.count - 1
        while i >= start && entire(rows[i]) == nil { i -= 1 }
        var run: [Choice] = []
        while i >= start {
            guard let m = entire(rows[i]), m.groups.count > 3, let digit = m.groups[2]?.first, let n = digit.wholeNumberValue else { break }
            if let top = run.first, n + 1 != top.digit.wholeNumberValue { break }
            let label = (m.groups[3] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            run.insert(Choice(digit: digit, label: String(String.UnicodeScalarView(label.unicodeScalars.prefix(60))), marked: !(m.groups[1] ?? "").isEmpty), at: 0)
            i -= 1
        }
        if run.count < 2 || run.first?.digit != "1" { return [] }
        return run.filter { $0.marked } + run.filter { !$0.marked }
    }

    /// The match of a whole row, or nil.
    private static func entire(_ row: String) -> Rx.Match? {
        guard let m = choice.find(row), m.range.lowerBound == row.startIndex, m.range.upperBound == row.endIndex else { return nil }
        return m
    }

    private static let choice = Rx("^\\s*(❯\\s*)?([1-9])\\.\\s+(\\S.*)$")
}
