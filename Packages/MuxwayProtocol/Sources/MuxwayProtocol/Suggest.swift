import Foundation

/// The ghost word: while a shell pane is typed into, the rest of what the client thinks is being
/// typed, drawn dim after the cursor and taken on purpose. The client does not know where the
/// shell's prompt ends, so it keeps a shadow of the line from the keys it sent and shows a ghost
/// only where the screen's cursor row confirms it; without a shadow it takes the longest
/// word-boundary suffix of the row that some known line starts with. Nothing is sent until the
/// ghost is taken. The browser's `term/suggest.ts`.
public enum Suggest {
    /// One body sent to the pane: text, or a named key with a count.
    public enum Body: Equatable, Hashable, Sendable {
        case text(String)
        case key(String, count: Int = 1)
    }

    /// A cursor further right than any row is wide gets no ghost.
    static let maxColumn = 4096

    private static func string<S: Sequence>(_ s: S) -> String where S.Element == Unicode.Scalar {
        var v = String.UnicodeScalarView()
        v.append(contentsOf: s)
        return String(v)
    }

    private static func starts(_ s: String, _ prefix: String) -> Bool { s.unicodeScalars.starts(with: prefix.unicodeScalars) }

    /// The shadow after one body sent: text appends, Backspace takes a character, Enter and the
    /// keys that clear the line start it afresh, and a key the client cannot follow (history,
    /// completion, a move) makes it unknown (nil) until the next line starts.
    public static func nextShadow(_ shadow: String?, b: Body) -> String? {
        switch b {
        case .text(let text):
            guard let shadow, !text.unicodeScalars.contains("\n") else { return nil }
            return shadow + text
        case .key(let name, let count):
            switch name {
            case "Enter", "C-c", "C-u": return ""
            case "C-l": return shadow
            case "Space": return shadow.map { $0 + String(repeating: " ", count: min(max(count, 0), maxColumn)) }
            case "BSpace":
                return shadow.map {
                    let s = $0.unicodeScalars
                    return count <= 0 ? $0 : string(s.prefix(max(s.count - min(count, s.count), 0)))
                }
            default: return nil
            }
        }
    }

    // A row that starts with a prompt sign after at most a short prompt, with something after it.
    private static let prompt = Rx("^.{0,80}?[$#%>❯›]\\s+(\\S.*?)\\s*$")
    private static let choice = Rx("^[0-9]{1,2}[.)]\\s")

    /// The commands the screen shows were typed at a prompt, newest first, each once, the row
    /// `skip` (the cursor's) left out; a numbered choice is no command, and a line that looks like
    /// it carries a secret is never offered.
    public static func screenCommands(_ rows: [String], skip: Int = -1) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for i in rows.indices.reversed() {
            if i == skip { continue }
            guard let m = prompt.find(rows[i]), m.groups.count > 1, let c = m.groups[1] else { continue }
            if choice.contains(c) || Commands.looksSecret(c) || !seen.insert(c).inserted { continue }
            out.append(c)
        }
        return out
    }

    // Commands that take a file: after them one typed character is enough for a name; elsewhere
    // a name needs two, so a lone letter stays quiet.
    private static let fileCommands = Set("cd ls cat less more head tail vim vi nvim nano bat open code rm cp mv diff wc".split(separator: " ").map(String.init))
    private static let blanks = Rx("\\s+")

    /// A line of the pool that goes on from `typed`, or a name of the directory that goes on from
    /// its last word, after a space; a directory gets its slash. Nil when nothing does.
    public static func completion(_ typed: String, pool: [String], names: Names.Index? = nil) -> String? {
        if typed.isEmpty { return nil }
        let t = Array(typed.unicodeScalars)
        for line in pool {
            let l = line.unicodeScalars
            if l.starts(with: t) && l.count > t.count { return string(l.dropFirst(t.count)) }
        }
        guard let names, let at = t.lastIndex(of: " "), at > 0 else { return nil }
        let word = Array(t[(at + 1)...])
        let head = blanks.split(String(typed.drop(while: { $0.unicodeScalars.allSatisfy { $0.properties.isWhitespace } }))).first ?? ""
        let least = fileCommands.contains(head) ? 1 : 2
        if string(word).utf16.count >= least {
            for name in names.names {
                let n = name.unicodeScalars
                if n.starts(with: word) && n.count != word.count && !n.contains(" ") {
                    return string(n.dropFirst(word.count)) + (names.kinds[name] == "dir" ? "/" : "")
                }
            }
        }
        return nil
    }

    /// The ghost for a cursor row: the text to draw after the cursor, or nil. `row` is the row's
    /// text, `cursorX` the cursor's cell, 1-based.
    public static func suggest(_ row: String, cursorX: Int, shadow: String?, pool: [String], names: Names.Index? = nil) -> String? {
        if cursorX < 1 || cursorX > maxColumn { return nil }
        let r = Array(row.unicodeScalars)
        // The row comes without its trailing blanks: the cursor may sit past its end.
        var before = Array(r.prefix(cursorX - 1))
        if before.count < cursorX - 1 { before.append(contentsOf: repeatElement(" ", count: cursorX - 1 - before.count)) }
        if !r.dropFirst(cursorX - 1).allSatisfy({ $0.properties.isWhitespace }) { return nil }
        if let shadow {
            let s = Array(shadow.unicodeScalars)
            if s.isEmpty || s.count > before.count || !before[(before.count - s.count)...].elementsEqual(s) { return nil }
            return completion(shadow, pool: pool, names: names)
        }
        // Unknown: the longest suffix that starts a word, two characters at least.
        if before.count < 2 { return nil }
        for i in 0...(before.count - 2) {
            if i > 0 && before[i - 1] != " " { continue }
            if before[i] == " " { continue }
            if let ghost = completion(string(before[i...]), pool: pool, names: names) { return ghost }
        }
        return nil
    }

    private static let word = Rx("^\\s*\\S*\\s?")

    /// What a word-accept takes: the ghost up to and including the next blank.
    public static func firstWord(_ ghost: String) -> String { word.find(ghost)?.value ?? ghost }
}
