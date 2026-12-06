import Foundation

/// The blocks of a screen, as Claude Code and its kind print them: a run of rows down one bar
/// (│ ┃ | >), a ● or ❯ row with the rows indented under it, a ⎿ result with its rows. A block is
/// what a long press copies: the text without the bar, the marker and the indent, the rows inside
/// kept as they are. The browser's `term/blocks.ts`, row for row.
public enum Blocks {
    public struct Block: Equatable, Hashable, Sendable {
        public var start: Int
        public var end: Int
        public var text: String
        public init(start: Int, end: Int, text: String) { self.start = start; self.end = end; self.text = text }
    }

    // Each takes the whole row or nothing.
    private static let bar = Rx(#"^([\#(JavaText.s)]*)([│┃|>])( ?)(\#(JavaText.dot)*)\z"#)
    private static let bullet = Rx(#"^([\#(JavaText.s)]*)([●❯⏺✻✶✽✢·⎿])( +)(\#(JavaText.dot)*)\z"#)

    private static func group(_ m: Rx.Match, _ i: Int) -> String { (i < m.groups.count ? m.groups[i] : nil) ?? "" }

    public static func find(_ lines: [String]) -> [Block] {
        var out: [Block] = []
        var i = 0
        while i < lines.count {
            if let b = bar.find(lines[i]), !JavaText.isBlank(group(b, 4)) {
                var j = i
                var rows: [String] = []
                while j < lines.count {
                    guard let m = bar.find(lines[j]) else { break }
                    if group(m, 1) != group(b, 1) || group(m, 2) != group(b, 2) { break }
                    rows.append(group(m, 4))
                    j += 1
                }
                out.append(Block(start: i, end: j - 1, text: trimEnd(rows)))
                i = j
                continue
            }
            if let m = bullet.find(lines[i]), !JavaText.isBlank(group(m, 4)) {
                let indent = group(m, 1).unicodeScalars.count + group(m, 2).unicodeScalars.count + group(m, 3).unicodeScalars.count
                var rows = [group(m, 4)]
                var j = i + 1
                while j < lines.count {
                    let row = lines[j]
                    if JavaText.isBlank(row) {
                        if j + 1 < lines.count, under(lines[j + 1], indent), !bullet.matches(lines[j + 1]), !bar.matches(lines[j + 1]) {
                            rows.append("")
                            j += 1
                            continue
                        }
                        break
                    }
                    if !under(row, indent) || bullet.matches(row) || bar.matches(row) { break }
                    rows.append(String(row.unicodeScalars.dropFirst(indent)))
                    j += 1
                }
                out.append(Block(start: i, end: j - 1, text: trimEnd(rows)))
                i = j
                continue
            }
            i += 1
        }
        return out
    }

    /// The block `row` belongs to, if any.
    public static func at(_ all: [Block], row: Int) -> Block? { all.first { row >= $0.start && row <= $0.end } }

    private static func under(_ row: String, _ indent: Int) -> Bool {
        let u = row.unicodeScalars
        return u.count > indent && u.prefix(indent).allSatisfy(JavaText.isWhitespace)
    }

    private static func trimEnd(_ all: [String]) -> String {
        var rows = all
        while let last = rows.last, JavaText.isBlank(last) { rows.removeLast() }
        return rows.map(JavaText.trimEnd).joined(separator: "\n")
    }
}
