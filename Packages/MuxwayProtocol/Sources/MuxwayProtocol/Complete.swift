import Foundation

/// Completion on the input line, the browser's `term/complete.ts`: the first word gets the
/// program's own, the AI CLI's slash commands, the command row's first, or for a shell its
/// starters and the lines sent before; any word, two letters in, also gets the words on the
/// pane's screen, newest first, marked so a tap takes one and send sends the line as typed.
/// Nothing the hub said is ever offered.
///
/// A caret, and a word's start, count the text's unicode scalars.
public enum Complete {
    /// How many are offered at once.
    public static let max = 8

    /// Screen words kept at most.
    public static let maxWords = 400

    /// An offer: a command the program takes, or a word from the screen.
    public struct Offer: Equatable, Hashable, Sendable {
        public var text: String
        public var word: Bool
        public init(text: String, word: Bool) { self.text = text; self.word = word }
    }

    /// The word the caret is at the end of: the word, where it starts, whether it is the line's first.
    public struct At: Equatable, Hashable, Sendable {
        public var word: String
        public var start: Int
        public var first: Bool
        public init(word: String, start: Int, first: Bool) { self.word = word; self.start = start; self.first = first }
    }

    private static let tail = Rx("(\\S+)$")
    private static let split = Rx("[\\s|│┃()\\[\\]{}<>\"'`,;]+")
    private static let edge = Rx("^[.:!?]+|[.:!?]+$")
    // Nothing but what is no ASCII letter or digit, as the other clients' \W reads it.
    private static let punctuation = Rx("^[^A-Za-z0-9]+$")

    private static func string(_ s: ArraySlice<Unicode.Scalar>) -> String { String(String.UnicodeScalarView(s)) }

    private static func blank(_ s: String) -> Bool { s.unicodeScalars.allSatisfy { $0.properties.isWhitespace } }

    private static func starts(_ s: String, _ prefix: String) -> Bool { s.unicodeScalars.starts(with: prefix.unicodeScalars) }

    public static func wordAt(_ text: String, caret: Int) -> At? {
        let s = Array(text.unicodeScalars)
        if caret < 0 || caret > s.count { return nil }
        let before = string(s[..<caret])
        guard let m = tail.find(before) else { return nil }
        if caret < s.count && !s[caret].properties.isWhitespace { return nil }
        let start = Swift.max(caret - m.value.unicodeScalars.count, 0)
        return At(word: m.value, start: start, first: blank(string(s[..<start])))
    }

    /// The commands for a first word, then the screen's `words` for any word two letters in.
    public static func offers(_ p: Pane, text: String, caret: Int, recent: [String], words: [String] = []) -> [Offer] {
        guard let at = wordAt(text, caret: caret) else { return [] }
        var out: [Offer] = []
        var seen = Set<String>()
        if at.first {
            let pool: [String]
            switch Lens.agent(p) {
            case .claude: pool = Commands.claude.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) } + slash
            case .codex: pool = Commands.codex.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            case .antigravity: pool = Commands.antigravity.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            default: pool = Commands.isShell(p.command) ? Commands.shell.map { $0.text } + recent : []
            }
            for c in pool where starts(c, at.word) && seen.insert(c).inserted { out.append(Offer(text: c, word: false)) }
        }
        if at.word.utf16.count >= 2 {
            let low = at.word.lowercased()
            for w in words where w != at.word && starts(w.lowercased(), low) && seen.insert(w).inserted { out.append(Offer(text: w, word: true)) }
        }
        return Array(out.prefix(max))
    }

    /// The words on a screen worth offering: three characters or more, not punctuation alone, the last printed first, each once.
    public static func screenWords(_ content: String) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for part in split.split(content).reversed() {
            if out.count >= maxWords { break }
            let w = edge.replace(part, with: "")
            if w.utf16.count < 3 || punctuation.matches(w) || !seen.insert(w).inserted { continue }
            out.append(w)
        }
        return out
    }

    /// Claude Code's slash commands, beyond the ones the command row already carries.
    public static let slash: [String] = [
        "/add-dir", "/agents", "/bug", "/clear", "/compact", "/config", "/context", "/cost",
        "/doctor", "/exit", "/export", "/help", "/hooks", "/ide", "/init", "/login", "/logout",
        "/mcp", "/memory", "/model", "/permissions", "/pr-comments", "/release-notes", "/rename",
        "/resume", "/review", "/sandbox", "/security-review", "/stats", "/status",
        "/terminal-setup", "/usage", "/vim",
    ]

    private static let first = Rx("^\\s*(\\S+)$")
    private static let leadingBlank = Rx("^[^\\S\\n]")

    /// The first word of `text` when the caret is at its end and only blanks come before it.
    public static func firstWord(_ text: String, caret: Int) -> String? {
        let s = Array(text.unicodeScalars)
        if caret < 0 || caret > s.count { return nil }
        let before = string(s[..<caret])
        guard let m = first.find(before), m.range.lowerBound == before.startIndex, m.range.upperBound == before.endIndex,
              m.groups.count > 1, let word = m.groups[1] else { return nil }
        return caret == s.count || s[caret].properties.isWhitespace ? word : nil
    }

    /// What the pane's program offers for the word being typed; the commands only, as before.
    public static func forPane(_ p: Pane, text: String, caret: Int, recent: [String]) -> [String] {
        offers(p, text: text, caret: caret, recent: recent).filter { !$0.word }.map { $0.text }
    }

    /// `text` with the word at the caret replaced by `pick` and a space after it, and where the caret goes.
    public static func take(_ text: String, caret: Int, pick: String) -> (text: String, caret: Int) {
        let s = Array(text.unicodeScalars)
        let c = min(Swift.max(caret, 0), s.count)
        let start = wordAt(text, caret: c)?.start ?? c
        let rest = leadingBlank.replace(string(s[c...]), with: "")
        return (string(s[..<start]) + pick + " " + rest, start + pick.unicodeScalars.count + 1)
    }
}
