import Foundation

/// Markdown as blocks and inline runs, the browser's subset: headings, paragraphs, lists,
/// quotes, fenced and indented code, tables, rules; inline code, emphasis, strong, strike and
/// links. Anything else is the text it is; no tag in a file reaches the screen.
public enum Markdown {
    public indirect enum Block: Equatable, Hashable, Sendable {
        case heading(level: Int, text: String)
        case para(text: String)
        case code(lang: String, text: String)
        case quote(blocks: [Block])
        case items(ordered: Bool, items: [[Block]])
        case table(head: [String], rows: [[String]])
        case rule
    }

    /// One run of inline text; `href` is a web address the run links to.
    public struct Span: Equatable, Hashable, Sendable {
        public var text: String
        public var code: Bool
        public var bold: Bool
        public var italic: Bool
        public var strike: Bool
        public var href: String?
        public init(text: String, code: Bool = false, bold: Bool = false, italic: Bool = false, strike: Bool = false, href: String? = nil) {
            self.text = text; self.code = code; self.bold = bold; self.italic = italic; self.strike = strike; self.href = href
        }
    }

    /// Quotes in quotes and lists in lists are followed this deep, and marks inside marks; what
    /// lies deeper is the text it is. A file is the host's, and its depth is not this client's stack.
    static let maxDepth = 48

    private static let s = "[" + JavaText.s + "]"
    private static let notS = "[^" + JavaText.s + "]"
    private static let dot = JavaText.dot

    private static let fence = Rx(#"^(\#(s){0,3})(`{3,}|~{3,})\#(s)*([A-Za-z0-9_+-]*)\#(s)*$"#)
    private static let heading = Rx(#"^\#(s){0,3}(#{1,6})\#(s)+(\#(dot)*?)\#(s)*#*\#(s)*$"#)
    private static let rule = Rx(#"^\#(s){0,3}([-*_])(\#(s)*\1){2,}\#(s)*$"#)
    private static let item = Rx(#"^(\#(s)*)([-*+]|[0-9]{1,9}[.)])\#(s)+(\#(dot)*)$"#)
    private static let quote = Rx(#"^\#(s){0,3}>\#(s)?(\#(dot)*)$"#)
    private static let tableSep = Rx(#"^\#(s)*\|?\#(s)*:?-+:?\#(s)*(\|\#(s)*:?-+:?\#(s)*)*\|?\#(s)*$"#)
    private static let inlineMarks = Rx(
        #"(`+)([^`]|[^`][\s\S]*?[^`])\1(?!`)|\*\*(\#(dot)+?)\*\*|__(\#(dot)+?)__|~~(\#(dot)+?)~~|\*(?=\#(notS))(\#(dot)+?)(?<=\#(notS))\*|_(?=\#(notS))([^_]+?)(?<=\#(notS))_|\[([^\]]+)\]\(([^)\#(JavaText.s)]+)\)"#
    )

    public static func parse(_ src: String) -> [Block] {
        // Every line end is one `\n`, then the lines.
        var lines: [String] = []
        var line = String.UnicodeScalarView()
        var afterReturn = false
        for c in src.unicodeScalars {
            if c == "\n" && afterReturn { afterReturn = false; continue }
            afterReturn = c == "\r"
            if c == "\n" || c == "\r" {
                lines.append(String(line))
                line = String.UnicodeScalarView()
            } else {
                line.append(c)
            }
        }
        lines.append(String(line))
        return blocks(lines, 0)
    }

    private static func group(_ m: Rx.Match, _ i: Int) -> String { (i < m.groups.count ? m.groups[i] : nil) ?? "" }

    private static func blank(_ s: String) -> Bool { JavaText.isBlank(s) }

    /// A row of indented code: four spaces or a tab in front.
    private static func indented(_ s: String) -> Bool { JavaText.starts(s, "    ") || JavaText.starts(s, "\t") }

    private static func ordered(_ m: Rx.Match) -> Bool {
        group(m, 2).unicodeScalars.first.map { ("0"..."9").contains($0) } ?? false
    }

    private static func blocks(_ ls: [String], _ depth: Int) -> [Block] {
        if depth > maxDepth {
            let text = ls.map(JavaText.trim).filter { !$0.isEmpty }.joined(separator: "\n")
            return text.isEmpty ? [] : [.para(text: text)]
        }
        var out: [Block] = []
        var i = 0
        while i < ls.count {
            let line = ls[i]
            if blank(line) { i += 1; continue }
            if let f = fence.find(line) {
                let mark = group(f, 2)
                var body: [String] = []
                var j = i + 1
                while j < ls.count && !JavaText.starts(JavaText.trim(ls[j]), mark) { body.append(ls[j]); j += 1 }
                out.append(.code(lang: group(f, 3).lowercased(), text: body.joined(separator: "\n")))
                i = j + 1
                continue
            }
            if let h = heading.find(line) {
                out.append(.heading(level: group(h, 1).unicodeScalars.count, text: group(h, 2)))
                i += 1
                continue
            }
            if rule.matches(line) { out.append(.rule); i += 1; continue }
            if quote.matches(line) {
                var inner: [String] = []
                while i < ls.count && quote.matches(ls[i]) {
                    inner.append(quote.find(ls[i]).map { group($0, 1) } ?? "")
                    i += 1
                }
                out.append(.quote(blocks: blocks(inner, depth + 1)))
                continue
            }
            if let it0 = item.find(line) {
                let indent = group(it0, 1).unicodeScalars.count
                let isOrdered = ordered(it0)
                var items: [[Block]] = []
                while i < ls.count {
                    guard let m = item.find(ls[i]) else { break }
                    if group(m, 1).unicodeScalars.count != indent || ordered(m) != isOrdered { break }
                    var own = [group(m, 3)]
                    i += 1
                    // The rows indented under the item belong to it, a nested list among them.
                    while i < ls.count {
                        let row = ls[i]
                        if blank(row) {
                            if i + 1 < ls.count, !blank(ls[i + 1]), leading(ls[i + 1]) > indent { own.append(""); i += 1; continue }
                            break
                        }
                        if leading(row) <= indent { break }
                        own.append(String(row.unicodeScalars.dropFirst(min(leading(row), indent + 2))))
                        i += 1
                    }
                    items.append(blocks(own, depth + 1))
                }
                out.append(.items(ordered: isOrdered, items: items))
                continue
            }
            if line.unicodeScalars.contains("|") && i + 1 < ls.count && tableSep.matches(ls[i + 1]) {
                let head = cells(line)
                var rows: [[String]] = []
                var j = i + 2
                while j < ls.count && ls[j].unicodeScalars.contains("|") && !blank(ls[j]) { rows.append(cells(ls[j])); j += 1 }
                out.append(.table(head: head, rows: rows))
                i = j
                continue
            }
            var afterPara = false
            if case .para = out.last { afterPara = true }
            if indented(line) && !afterPara {
                var body: [String] = []
                while i < ls.count && (indented(ls[i]) || blank(ls[i])) {
                    let row = ls[i].unicodeScalars
                    body.append(indented(ls[i]) ? String(row.dropFirst(row.first == "\t" ? 1 : 4)) : ls[i])
                    i += 1
                }
                while let last = body.last, blank(last) { body.removeLast() }
                out.append(.code(lang: "", text: body.joined(separator: "\n")))
                continue
            }
            var para: [String] = []
            while i < ls.count && !blank(ls[i]) && !fence.matches(ls[i]) && !heading.matches(ls[i]) && !rule.matches(ls[i])
                && !quote.matches(ls[i]) && !item.matches(ls[i]) {
                para.append(JavaText.trim(ls[i]))
                i += 1
            }
            // A row nothing above took and this would not take either is a paragraph of its own.
            if para.isEmpty { para.append(JavaText.trim(ls[i])); i += 1 }
            out.append(.para(text: para.joined(separator: "\n")))
        }
        return out
    }

    private static func leading(_ s: String) -> Int {
        var n = 0
        for c in s.unicodeScalars {
            if !JavaText.isWhitespace(c) { break }
            n += 1
        }
        return n
    }

    private static func cells(_ row: String) -> [String] {
        var r = Substring.UnicodeScalarView(JavaText.trim(row).unicodeScalars)
        if r.first == "|" { r = r.dropFirst() }
        if r.last == "|" { r = r.dropLast() }
        return r.split(separator: "|", omittingEmptySubsequences: false).map { JavaText.trim(String($0)) }
    }

    /// Code spans first, so nothing inside them is marked up; then strong, emphasis, strike and links.
    public static func inline(_ text: String, bold: Bool = false, italic: Bool = false, strike: Bool = false, href: String? = nil) -> [Span] {
        inline(text, bold, italic, strike, href, 0)
    }

    private static func inline(_ text: String, _ bold: Bool, _ italic: Bool, _ strike: Bool, _ href: String?, _ depth: Int) -> [Span] {
        func plain(_ s: Substring) -> Span { Span(text: String(s), bold: bold, italic: italic, strike: strike, href: href) }
        if depth > maxDepth { return text.isEmpty ? [] : [plain(Substring(text))] }
        var out: [Span] = []
        var at = text.startIndex
        for m in inlineMarks.findAll(text) {
            guard m.range.lowerBound >= at else { continue }
            func g(_ i: Int) -> String? { i < m.groups.count ? m.groups[i] : nil }
            if m.range.lowerBound > at { out.append(plain(text[at..<m.range.lowerBound])) }
            if let code = g(2) {
                var c = Substring.UnicodeScalarView(code.unicodeScalars)
                if c.count > 2 && c.first == " " && c.last == " " { c = c.dropFirst().dropLast() }
                out.append(Span(text: String(c), code: true, bold: bold, italic: italic, strike: strike, href: href))
            } else if let strong = g(3) ?? g(4) {
                out.append(contentsOf: inline(strong, true, italic, strike, href, depth + 1))
            } else if let struck = g(5) {
                out.append(contentsOf: inline(struck, bold, italic, true, href, depth + 1))
            } else if let emphasis = g(6) ?? g(7) {
                out.append(contentsOf: inline(emphasis, bold, true, strike, href, depth + 1))
            } else if let label = g(8) {
                let target = g(9) ?? ""
                let lower = target.lowercased()
                let web = JavaText.starts(lower, "http://") || JavaText.starts(lower, "https://")
                out.append(contentsOf: inline(label, bold, italic, strike, web ? target : href, depth + 1))
            }
            at = m.range.upperBound
        }
        if at < text.endIndex { out.append(plain(text[at...])) }
        return out
    }
}
