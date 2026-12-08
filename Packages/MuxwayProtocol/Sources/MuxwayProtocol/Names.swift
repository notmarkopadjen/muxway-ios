import Foundation

/// One entry of a directory as the host listed it: `kind` is `dir`, `file` or `other`.
public struct Entry: Equatable, Hashable, Sendable {
    public var name: String
    public var kind: String
    public init(name: String, kind: String) { self.name = name; self.kind = kind }
}

/// A directory the host listed: its resolved `path`, its `entries` in order, whether some were left out.
public struct Listing: Equatable, Hashable, Sendable {
    public var path: String
    public var entries: [Entry]
    public var truncated: Bool
    public init(path: String, entries: [Entry], truncated: Bool = false) { self.path = path; self.entries = entries; self.truncated = truncated }
}

/// How a tapped file opens: the file sheet, `cat`, or the person's own command with `{}` for the quoted name.
public enum OpenMode: Sendable { case preview, cat, command }

/// Names of the pane's directory, as the host listed them, found on the screen so a tap can act
/// on them: a directory is entered, a file opened the way the person set. Only a name the host
/// listed is ever a link, so what a program prints cannot invent one; a name whose entry is
/// neither a directory nor a file stays text. The browser's `term/names.ts`.
///
/// A column, and a mark's start and end, count the row's unicode scalars.
public enum Names {
    public static let maxEntries = 2000
    public static let maxName = 255
    public static let maxPath = 1024
    public static let kinds: Set<String> = ["dir", "file", "other"]

    /// A name on a row: where it is, what it is, and the entry's kind.
    public struct Mark: Equatable, Hashable, Sendable {
        public var start: Int
        public var end: Int
        public var name: String
        public var kind: String
        public init(start: Int, end: Int, name: String, kind: String) { self.start = start; self.end = end; self.name = name; self.kind = kind }
    }

    /// The index of a listing: the names that are directories or files, `names` in the host's
    /// order, and among them `odd`, the ones a split at the boundaries would cut, longest first.
    public struct Index: Sendable {
        public let kinds: [String: String]
        public let odd: [String]
        public let names: [String]

        /// `names` is the order the host listed `kinds` in; left out, it is the sorted one.
        public init(kinds: [String: String], odd: [String], names: [String]? = nil) {
            self.kinds = kinds
            self.odd = odd
            self.names = names?.filter { kinds[$0] != nil } ?? kinds.keys.sorted()
        }

        public var isEmpty: Bool { kinds.isEmpty }

        public static let empty = Index(kinds: [:], odd: [])
    }

    // Where a name may begin and end on a row: the row's edge, blank space, a bar, a quote or
    // a bracket, as a listing, a tree, a git status or prose set them off; after it also the
    // mark `ls -F` adds and the punctuation of a sentence.
    private static let before: Set<Unicode.Scalar> = [" ", "\t", "│", "┃", "|", "'", "\"", "`", "(", "[", "{", "<"]
    private static let after: Set<Unicode.Scalar> = [" ", "\t", "│", "┃", "|", "'", "\"", "`", ")", "]", "}", ">"]
    private static let punct: Set<Unicode.Scalar> = [",", ";", ":", ".", "!", "?"]
    private static let classifier: Set<Unicode.Scalar> = ["/", "*", "@", "="]

    public static func index(_ entries: [Entry]) -> Index {
        var kinds: [String: String] = [:]
        var names: [String] = []
        var odd: [String] = []
        for e in entries {
            if e.kind != "dir" && e.kind != "file" { continue }
            if e.name.isEmpty || e.name == "." || e.name == ".." || kinds[e.name] != nil { continue }
            kinds[e.name] = e.kind
            names.append(e.name)
            if e.name.unicodeScalars.contains(where: { before.contains($0) || after.contains($0) }) { odd.append(e.name) }
        }
        // Longest first, and of two as long the one listed first.
        let sorted = odd.enumerated().sorted { a, b in
            let la = a.element.unicodeScalars.count, lb = b.element.unicodeScalars.count
            return la != lb ? la > lb : a.offset < b.offset
        }.map { $0.element }
        return Index(kinds: kinds, odd: sorted, names: names)
    }

    private static func endsWell(_ line: [Unicode.Scalar], _ end: Int) -> Bool {
        if end >= line.count { return true }
        let c = line[end]
        if after.contains(c) || punct.contains(c) { return true }
        if classifier.contains(c) {
            if end + 1 >= line.count { return true }
            let d = line[end + 1]
            return after.contains(d) || punct.contains(d)
        }
        return false
    }

    private static func startsWell(_ line: [Unicode.Scalar], _ start: Int) -> Bool { start == 0 || before.contains(line[start - 1]) }

    /// Where `name` is in `line` at or after `from`, or -1.
    private static func indexOf(_ line: [Unicode.Scalar], _ name: [Unicode.Scalar], from: Int) -> Int {
        guard let head = name.first, from >= 0, line.count >= name.count else { return -1 }
        var at = from
        let last = line.count - name.count
        while at <= last {
            if line[at] == head && line[at..<(at + name.count)].elementsEqual(name) { return at }
            at += 1
        }
        return -1
    }

    private static func string(_ s: ArraySlice<Unicode.Scalar>) -> String { String(String.UnicodeScalarView(s)) }

    /// The names found on one row, in order, none overlapping another.
    public static func find(_ line: String, index: Index) -> [Mark] {
        if index.isEmpty { return [] }
        let line = Array(line.unicodeScalars)
        var out: [Mark] = []
        func free(_ start: Int, _ end: Int) -> Bool { !out.contains { $0.start < end && start < $0.end } }
        // The odd names first, by their own scan.
        for name in index.odd {
            guard let kind = index.kinds[name] else { continue }
            let scalars = Array(name.unicodeScalars)
            var at = indexOf(line, scalars, from: 0)
            while at >= 0 {
                let end = at + scalars.count
                if startsWell(line, at) && endsWell(line, end) && free(at, end) { out.append(Mark(start: at, end: end, name: name, kind: kind)) }
                at = indexOf(line, scalars, from: at + 1)
            }
        }
        // Then every run between boundaries, with a classifier or the sentence's punctuation
        // after it taken off.
        var at = 0
        while at < line.count {
            if before.contains(line[at]) || after.contains(line[at]) { at += 1; continue }
            var end = at
            while end < line.count && !before.contains(line[end]) && !after.contains(line[end]) { end += 1 }
            var stop = end
            while stop > at && punct.contains(line[stop - 1]) { stop -= 1 }
            if stop > at && classifier.contains(line[stop - 1]) && stop - 1 > at && index.kinds[string(line[at..<(stop - 1)])] != nil { stop -= 1 }
            // The name is the host's own spelling of it: a dictionary finds a string by its
            // canonical form, and the line a tap types must name the file as the host has it.
            if let i = index.kinds.index(forKey: string(line[at..<stop])), free(at, stop) {
                out.append(Mark(start: at, end: stop, name: index.kinds[i].key, kind: index.kinds[i].value))
            }
            at = end
        }
        // No two overlap, so no two start at the same place.
        out.sort { $0.start < $1.start }
        return out
    }

    /// The name, if any, that column `col` (0-based) of `line` falls in.
    public static func at(_ line: String, col: Int, index: Index) -> Mark? { find(line, index: index).first { col >= $0.start && col < $0.end } }

    /// Every `part` of `s` replaced by `with`, scalar by scalar: a combining mark after a quote
    /// does not hide the quote, as it would from a search by character.
    private static func replace(_ s: String, _ part: String, with: String) -> String {
        let line = Array(s.unicodeScalars), part = Array(part.unicodeScalars)
        if part.isEmpty { return s }
        var out = String.UnicodeScalarView()
        var at = 0
        while true {
            let hit = indexOf(line, part, from: at)
            if hit < 0 { break }
            out.append(contentsOf: line[at..<hit])
            out.append(contentsOf: with.unicodeScalars)
            at = hit + part.count
        }
        out.append(contentsOf: line[at...])
        return String(out)
    }

    /// A name as a shell takes it whole, whatever is in it.
    public static func shellQuote(_ name: String) -> String { "'" + replace(name, "'", with: "'\\''") + "'" }

    /// The line a tap types, or nil when the sheet opens the file instead.
    public static func lineFor(_ kind: String, name: String, mode: OpenMode, command: String) -> String? {
        let q = shellQuote(name)
        if kind == "dir" { return "cd -- \(q)" }
        switch mode {
        case .cat: return "cat -- \(q)"
        case .command:
            let c = command.trimmingCharacters(in: .whitespacesAndNewlines)
            if c.isEmpty { return nil }
            return indexOf(Array(c.unicodeScalars), ["{", "}"], from: 0) >= 0 ? replace(c, "{}", with: q) : "\(c) \(q)"
        case .preview: return nil
        }
    }

    /// What a tap does, in words.
    public static func titleFor(_ kind: String, name: String, mode: OpenMode, command: String) -> String {
        if kind == "dir" { return "cd \(name)" }
        if mode == .cat { return "cat \(name)" }
        if mode == .command && !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return lineFor(kind, name: name, mode: mode, command: command).map { replace($0, shellQuote(name), with: name) } ?? name
        }
        return "preview \(name)"
    }
}
