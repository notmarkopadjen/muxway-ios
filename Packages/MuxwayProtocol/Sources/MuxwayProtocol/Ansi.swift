import Foundation

/// Pane content with colour. The hub sends tmux's escape sequences when asked (`ansi=1`);
/// this keeps the SGR ones (colours and attributes) and the links a program names (OSC 8),
/// drops every other sequence and control character, and turns the result into rows of
/// styled spans. Nothing else is interpreted.
public enum Ansi {
    /// The terminal's default colour.
    public static let `default` = -1

    /// Set on a 24-bit colour; below it the value is a palette index 0..255.
    public static let rgb = 1 << 24

    /// The longest address a program may name for a link.
    public static let maxHref = 2048

    public struct Style: Equatable, Hashable, Sendable {
        public var fg: Int
        public var bg: Int
        public var bold: Bool
        public var dim: Bool
        public var italic: Bool
        public var underline: Bool
        public var inverse: Bool
        /// The address a program named for this run of text (OSC 8); nil for text.
        public var href: String?

        public init(fg: Int = Ansi.default, bg: Int = Ansi.default, bold: Bool = false, dim: Bool = false, italic: Bool = false,
                    underline: Bool = false, inverse: Bool = false, href: String? = nil) {
            self.fg = fg; self.bg = bg; self.bold = bold; self.dim = dim; self.italic = italic
            self.underline = underline; self.inverse = inverse; self.href = href
        }

        public static let plain = Style()
    }

    public struct Span: Equatable, Hashable, Sendable {
        public var text: String
        public var style: Style
        public init(text: String, style: Style) { self.text = text; self.style = style }
    }

    /// Printable text, newlines, expanded tabs and SGR sequences, and with `links` the OSC 8
    /// links whose address may be followed (each put back in one shape); everything else is dropped.
    public static func keep(_ text: String, links: Bool = true) -> String {
        let s = Array(text.unicodeScalars)
        var out = String.UnicodeScalarView()
        var col = 0
        var i = 0
        while i < s.count {
            let c = s[i].value
            if c == 0x1b {
                let end = min(Input.escapeEnd(s, i), s.count)
                if isSgr(s, i, end) {
                    out.append(contentsOf: s[i..<end])
                } else if links, let address = link(s, i, end) {
                    out.append(contentsOf: "\u{1b}]8;;".unicodeScalars)
                    out.append(contentsOf: address.unicodeScalars)
                    out.append(contentsOf: "\u{1b}\\".unicodeScalars)
                }
                i = max(end, i + 1)
                continue
            }
            if c == 0x0a {
                out.append(s[i]); col = 0
            } else if c == 0x09 {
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

    /// The text without any sequence, for places that cannot show colour.
    public static func plain(_ s: String) -> String { Input.screen(s) }

    /// Rows of spans; a row longer than `cols` (when above 0) is cut as the terminal shows it.
    public static func rows(_ text: String, cols: Int) -> [[Span]] {
        let s = Array(text.unicodeScalars)
        var rows: [[Span]] = []
        var row: [Span] = []
        var run = String.UnicodeScalarView()
        var style = Style.plain
        var col = 0
        func flush() {
            if !run.isEmpty { row.append(Span(text: String(run), style: style)); run = String.UnicodeScalarView() }
        }
        func endRow() {
            flush()
            rows.append(row)
            row = []
            col = 0
        }
        var i = 0
        while i < s.count {
            let c = s[i].value
            if c == 0x1b {
                let end = min(Input.escapeEnd(s, i), s.count)
                var next = style
                if isSgr(s, i, end) {
                    next = apply(style, JavaText.string(s[(i + 2)..<(end - 1)]))
                } else if let address = link(s, i, end) {
                    next.href = address.isEmpty ? nil : address
                }
                if next != style { flush(); style = next }
                i = max(end, i + 1)
                continue
            }
            if c == 0x0a {
                endRow()
            } else if c >= 0x20 && c != 0x7f && (c < 0x80 || c > 0x9f) {
                if cols > 0 && col >= cols { endRow() }
                run.append(s[i])
                col += 1
            }
            i += 1
        }
        flush()
        if !row.isEmpty || rows.isEmpty { rows.append(row) }
        return rows
    }

    /// The address the span at column `col` (0-based) of `row` carries, if a program named one.
    public static func hrefAt(_ row: [Span], col: Int) -> String? {
        var at = 0
        for s in row {
            let n = s.text.unicodeScalars.count
            if col < at + n { return col >= at ? s.style.href : nil }
            at += n
        }
        return nil
    }

    /// An OSC 8 sequence's address: `ESC ] 8 ; <params> ; <address>` ended by BEL or ST. The
    /// address when it is one the phone may open, "" when the sequence closes a link or names an
    /// address it may not, nil when this is no OSC 8 at all.
    private static func link(_ s: [Unicode.Scalar], _ start: Int, _ end: Int) -> String? {
        if end - start < 5 || s[start + 1] != "]" || s[start + 2] != "8" || s[start + 3] != ";" { return nil }
        var stop = end
        if stop > start && s[stop - 1].value == 0x07 {
            stop -= 1
        } else if stop - 1 > start && s[stop - 1] == "\\" && s[stop - 2].value == 0x1b {
            stop -= 2
        }
        var semi = start + 4
        while semi < stop && s[semi] != ";" { semi += 1 }
        if semi >= stop { return "" }
        return target(JavaText.string(s[(semi + 1)..<stop])) ?? ""
    }

    /// `uri` when it is http or https, not overlong and free of control and space characters; else nil.
    public static func target(_ uri: String) -> String? {
        if uri.utf16.count > maxHref { return nil }
        let u = Array(uri.unicodeScalars)
        if u.contains(where: { $0.value <= 0x20 || $0.value == 0x7f || ($0.value >= 0x80 && $0.value <= 0x9f) }) { return nil }
        var at = -1
        var i = 0
        while i + 2 < u.count {
            if u[i] == ":" && u[i + 1] == "/" && u[i + 2] == "/" { at = i; break }
            i += 1
        }
        if at < 0 { return nil }
        let scheme = JavaText.string(u[0..<at]).lowercased()
        if scheme != "http" && scheme != "https" { return nil }
        return uri.utf16.count > scheme.utf16.count + 3 ? uri : nil
    }

    /// `ESC [ <digits ; :> m` and nothing else.
    private static func isSgr(_ s: [Unicode.Scalar], _ start: Int, _ end: Int) -> Bool {
        if end - start < 3 || s[start + 1] != "[" || s[end - 1] != "m" { return false }
        for j in (start + 2)..<(end - 1) {
            let c = s[j]
            if !("0"..."9").contains(c) && c != ";" && c != ":" { return false }
        }
        return true
    }

    private static func apply(_ style: Style, _ params: String) -> Style {
        var st = style
        let parts = JavaText.split(params, ";")
        var i = 0
        while i < parts.count {
            let part = parts[i]
            if part.unicodeScalars.contains(":") {
                // Colon form: 38:5:n, 38:2:r:g:b or 38:2::r:g:b (with a colour space id).
                let sub = JavaText.split(part, ":").map(num)
                let code = sub[0]
                if (code == 38 || code == 48) && sub.count >= 2 {
                    var colour: Int?
                    if sub[1] == 5 && sub.count >= 3 {
                        colour = min(max(sub[2], 0), 255)
                    } else if sub[1] == 2 && sub.count >= 6 {
                        colour = colourOf(sub[3], sub[4], sub[5])
                    } else if sub[1] == 2 && sub.count >= 5 {
                        colour = colourOf(sub[2], sub[3], sub[4])
                    }
                    if let colour { if code == 38 { st.fg = colour } else { st.bg = colour } }
                }
                i += 1
                continue
            }
            let n = num(part)
            switch n {
            case 0: st = Style(href: st.href)
            case 1: st.bold = true
            case 2: st.dim = true
            case 3: st.italic = true
            case 4: st.underline = true
            case 7: st.inverse = true
            case 22: st.bold = false; st.dim = false
            case 23: st.italic = false
            case 24: st.underline = false
            case 27: st.inverse = false
            case 30...37: st.fg = n - 30
            case 39: st.fg = Ansi.default
            case 40...47: st.bg = n - 40
            case 49: st.bg = Ansi.default
            case 90...97: st.fg = n - 90 + 8
            case 100...107: st.bg = n - 100 + 8
            case 38, 48:
                let mode: Int? = i + 1 < parts.count ? num(parts[i + 1]) : nil
                var colour: Int?
                if mode == 5 {
                    if i + 2 < parts.count { colour = min(max(num(parts[i + 2]), 0), 255) }
                    i += 2
                } else if mode == 2 {
                    if i + 4 < parts.count {
                        colour = colourOf(num(parts[i + 2]), num(parts[i + 3]), num(parts[i + 4]))
                        i += 4
                    } else {
                        i = parts.count
                    }
                }
                if let colour { if n == 38 { st.fg = colour } else { st.bg = colour } }
            default: break
            }
            i += 1
        }
        return st
    }

    private static func colourOf(_ r: Int, _ g: Int, _ b: Int) -> Int {
        rgb | (min(max(r, 0), 255) << 16) | (min(max(g, 0), 255) << 8) | min(max(b, 0), 255)
    }

    /// A parameter as a small non-negative number; empty is 0, anything odd is 0.
    private static func num(_ s: String) -> Int {
        let u = s.unicodeScalars
        if u.isEmpty || u.count > 5 || !u.allSatisfy({ ("0"..."9").contains($0) }) { return 0 }
        return Int(s) ?? 0
    }
}

/// The text rules the other clients' code takes from its platform, spelled out so that this one
/// reads a hostile row the same way: whitespace as their `trim` and `isBlank` know it, the
/// classes `\s`, `\w` and `.` as their patterns mean them (ICU's are wider), lengths and order
/// in UTF-16 units, and searches by unicode scalar, never by grapheme.
enum JavaText {
    /// `\s` of the other clients' patterns: the ASCII blanks. For use inside a class.
    static let s = #" \t\n\x0B\f\r"#
    /// `\w`: ASCII letters, digits and `_`. For use inside a class.
    static let w = "A-Za-z0-9_"
    /// `.`: anything but a line's end.
    static let dot = #"[^\n\r\u0085  ]"#

    /// A pattern for `words` (letters, digits and `|`) in either case of ASCII, no wider.
    static func anyCase(_ words: String) -> String {
        var out = ""
        for c in words.unicodeScalars {
            if ("a"..."z").contains(c) {
                out += "[\(c)\(String(c).uppercased())]"
            } else {
                out.unicodeScalars.append(c)
            }
        }
        return out
    }

    static func string<S: Sequence>(_ scalars: S) -> String where S.Element == Unicode.Scalar {
        var v = String.UnicodeScalarView()
        v.append(contentsOf: scalars)
        return String(v)
    }

    static func isWhitespace(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x09...0x0d, 0x1c...0x1f: return true
        case 0x85: return false
        default: return c.properties.isWhitespace
        }
    }

    static func isBlank(_ s: String) -> Bool { s.unicodeScalars.allSatisfy(isWhitespace) }

    static func trimStart(_ s: String) -> String {
        let u = s.unicodeScalars
        guard let first = u.firstIndex(where: { !isWhitespace($0) }) else { return "" }
        return String(u[first...])
    }

    static func trimEnd(_ s: String) -> String {
        let u = s.unicodeScalars
        guard let last = u.lastIndex(where: { !isWhitespace($0) }) else { return "" }
        return String(u[...last])
    }

    static func trim(_ s: String) -> String { trimEnd(trimStart(s)) }

    /// The pieces of `s` between every `sep`, the empty ones too.
    static func split(_ s: String, _ sep: Unicode.Scalar) -> [String] {
        s.unicodeScalars.split(separator: sep, omittingEmptySubsequences: false).map { String($0) }
    }

    static func starts(_ s: String, _ prefix: String) -> Bool { s.unicodeScalars.starts(with: prefix.unicodeScalars) }

    static func ends(_ s: String, _ suffix: String) -> Bool { s.unicodeScalars.reversed().starts(with: suffix.unicodeScalars.reversed()) }

    /// What follows the last `sep`; all of `s` when there is none.
    static func afterLast(_ s: String, _ sep: Unicode.Scalar) -> String {
        let u = s.unicodeScalars
        guard let i = u.lastIndex(of: sep) else { return s }
        return String(u[u.index(after: i)...])
    }

    /// The first `n` UTF-16 units of `s`, never half of a pair.
    static func take(_ s: String, _ n: Int) -> String {
        if n <= 0 { return "" }
        if s.utf16.count <= n { return s }
        var units = 0
        var out = String.UnicodeScalarView()
        for c in s.unicodeScalars {
            let size = c.value > 0xffff ? 2 : 1
            if units + size > n { break }
            out.append(c)
            units += size
        }
        return String(out)
    }

    /// The order the other clients sort names in: by UTF-16 unit.
    static func less(_ a: String, _ b: String) -> Bool { a.utf16.lexicographicallyPrecedes(b.utf16) }

    /// A sort that keeps equal elements in the order they came.
    static func sorted<T>(_ items: [T], by less: (T, T) -> Bool) -> [T] {
        items.enumerated().sorted { a, b in
            if less(a.element, b.element) { return true }
            if less(b.element, a.element) { return false }
            return a.offset < b.offset
        }.map { $0.element }
    }
}
