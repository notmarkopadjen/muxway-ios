import Foundation

/// What a client may type: text without control characters, or one of these keys.
public enum Input {
    public static let maxTextBytes = 4096

    /// Protocol name to label, in the order the key row shows them.
    public static let keys: [(name: String, label: String)] = [
        ("Enter", "Enter"), ("Tab", "Tab"), ("BTab", "S-Tab"), ("Escape", "Esc"), ("C-c", "^C"),
        ("Up", "↑"), ("Down", "↓"), ("Left", "←"), ("Right", "→"),
        ("BSpace", "BS"), ("C-d", "^D"), ("C-z", "^Z"), ("C-l", "^L"),
        ("PageUp", "PgUp"), ("PageDown", "PgDn"), ("Home", "Home"), ("End", "End"),
    ]

    /// The key row's groups, each tinted on its own: editing, direction, control, function.
    public enum Group: Sendable { case edit, nav, ctrl, fn }

    private static let navKeys: Set<String> = ["Up", "Down", "Left", "Right", "PageUp", "PageDown", "Home", "End"]
    private static let fnKey = Rx("^F[0-9]+$")

    public static func group(_ name: String) -> Group {
        if name.hasPrefix("C-") { return .ctrl }
        if fnKey.matches(name) { return .fn }
        if navKeys.contains(name) { return .nav }
        return .edit
    }

    /// Mouse buttons the protocol names; the wheel ones take a count.
    public static let buttons: Set<String> = ["left", "middle", "right", "wheelup", "wheeldown"]
    public static let wheel: Set<String> = ["wheelup", "wheeldown"]
    public static let maxWheel = 50

    /// A button at a cell with a notch count the hub takes: the count above one with the wheel only.
    public static func isMouse(_ button: String, _ x: Int, _ y: Int, _ count: Int) -> Bool {
        buttons.contains(button) && (1...500).contains(x) && (1...300).contains(y) && (1...maxWheel).contains(count)
            && (count == 1 || wheel.contains(button))
    }

    private static let named: Set<String> = Set([
        "Enter", "Tab", "BTab", "BSpace", "Escape", "Space", "Up", "Down", "Left", "Right",
        "PageUp", "PageDown", "Home", "End", "Insert", "Delete",
    ] + (1...12).map { "F\($0)" } + (0...9).map { "KP\($0)" } + ["KP/", "KP*", "KP-", "KP+", "KP.", "KPEnter"])

    // Characters that go with Ctrl or Alt: unshifted, no ';', which tmux reads as a command's end.
    private static let chordChars = Set("abcdefghijklmnopqrstuvwxyz0123456789`-=[]\\',./")

    /// The protocol's key grammar: C-, M-, S- in that order, each once, then a named key, a keypad
    /// key, or a character with Ctrl or Alt. The hub and the agent check it again.
    public static func isKey(_ name: String) -> Bool {
        if name.utf16.count > 16 { return false }
        var rest = Substring(name)
        var ctrl = false, meta = false, shift = false
        if rest.hasPrefix("C-") { ctrl = true; rest = rest.dropFirst(2) }
        if rest.hasPrefix("M-") { meta = true; rest = rest.dropFirst(2) }
        if rest.hasPrefix("S-") { shift = true; rest = rest.dropFirst(2) }
        if named.contains(String(rest)) { return true }
        return rest.count == 1 && chordChars.contains(rest.first!) && (ctrl || meta) && !shift
    }

    /// The names an agent took before the grammar; a host without `keys: 2` refuses the rest.
    public static let oldKeys: Set<String> = Set([
        "Enter", "Tab", "BTab", "BSpace", "Escape", "Space", "Up", "Down", "Left", "Right",
        "PageUp", "PageDown", "Home", "End", "Insert", "Delete",
        "C-c", "C-d", "C-z", "C-l", "C-a", "C-e", "C-u", "C-k", "C-w", "C-r", "C-x", "C-n", "C-p", "C-f",
    ] + (1...12).map { "F\($0)" })

    /// Drops C0, DEL and C1; the hub refuses them.
    public static func printable(_ s: String) -> String { clean(s, keepNewline: false, tabs: false) }

    /// What the input line sends: printable, the newline kept; the hub pastes a text with one.
    public static func typed(_ s: String) -> String { clean(s, keepNewline: true, tabs: false) }

    /// Keeps newlines, turns tabs into spaces, drops every other control character.
    public static func screen(_ s: String) -> String { clean(s, keepNewline: true, tabs: true) }

    private static func clean(_ text: String, keepNewline: Bool, tabs: Bool) -> String {
        let s = Array(text.unicodeScalars)
        var out = String.UnicodeScalarView()
        var col = 0
        var i = 0
        while i < s.count {
            let c = s[i].value
            if c == 0x1b { i = escapeEnd(s, i); continue }
            if c == 0x0a && keepNewline {
                out.append(s[i]); col = 0
            } else if c == 0x09 && tabs {
                let n = 8 - col % 8
                for _ in 0..<n { out.append(" ") }
                col += n
            } else if c >= 0x20 && c != 0x7f && (c < 0x80 || c > 0x9f) {
                out.append(s[i]); col += 1
            }
            i += 1
        }
        return String(out)
    }

    /// Index after an escape sequence starting at `i`: CSI to its final byte, OSC to BEL or ST, else past the final byte.
    static func escapeEnd(_ s: [Unicode.Scalar], _ i: Int) -> Int {
        if i + 1 >= s.count { return s.count }
        switch s[i + 1] {
        case "[":
            var j = i + 2
            while j < s.count && !(s[j].value >= 0x40 && s[j].value <= 0x7e) { j += 1 }
            return min(j + 1, s.count)
        case "]":
            var j = i + 2
            while j < s.count && s[j].value != 0x07 && !(s[j].value == 0x1b && j + 1 < s.count && s[j + 1] == "\\") { j += 1 }
            return min(j < s.count && s[j].value == 0x1b ? j + 2 : j + 1, s.count)
        default:
            // ESC, any intermediates (0x20..0x2F), one final byte.
            var j = i + 1
            while j < s.count && s[j].value >= 0x20 && s[j].value <= 0x2f { j += 1 }
            return min(j + 1, s.count)
        }
    }

    /// Cuts rows longer than cols into pieces; cols of 0 leaves them.
    public static func wrap(_ rows: [String], _ cols: Int) -> [String] {
        if cols <= 0 { return rows }
        var out: [String] = []
        out.reserveCapacity(rows.count)
        for row in rows {
            var r = Substring(row)
            while r.count > cols {
                out.append(String(r.prefix(cols)))
                r = r.dropFirst(cols)
            }
            out.append(String(r))
        }
        return out
    }

    public static func utf8Length(_ s: String) -> Int { s.utf8.count }

    public static let minChoices = 2
    public static let maxChoices = 8
    public static let maxChoice = 40

    /// One answer of a question: 1 to 40 printable characters without `|`, as the hub validates it.
    public static func isChoice(_ s: String) -> Bool {
        (1...maxChoice).contains(s.utf16.count) && printable(s) == s && !s.contains("|")
    }

    /// The hub's list of choices, or nothing when it does not fit: two to eight distinct choices.
    public static func choices(_ list: [String]) -> [String] {
        (minChoices...maxChoices).contains(list.count) && list.allSatisfy(isChoice) && Set(list).count == list.count ? list : []
    }
}
