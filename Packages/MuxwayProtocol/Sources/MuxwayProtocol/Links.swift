import Foundation

/// What a row's plain text links to, the browser's rules: a web address (http and https only),
/// a file of the host's inbox by the name the agent gave it, and, on a host with preview roots,
/// a path of a file the host shows. Whatever else a pane prints is text.
///
/// `start` and `end` are columns of the row: unicode scalars from its start, the end excluded.
public enum Links {
    public struct Link: Equatable, Hashable, Sendable {
        public var start: Int
        public var end: Int
        public var href: String
        public init(start: Int, end: Int, href: String) { self.start = start; self.end = end; self.href = href }
    }

    /// A file of the inbox: `name` is the whole of what travels.
    public struct FileLink: Equatable, Hashable, Sendable {
        public var start: Int
        public var end: Int
        public var name: String
        public init(start: Int, end: Int, name: String) { self.start = start; self.end = end; self.name = name }
    }

    /// A path as printed; where it leads is the host's to say.
    public struct PathLink: Equatable, Hashable, Sendable {
        public var start: Int
        public var end: Int
        public var path: String
        public init(start: Int, end: Int, path: String) { self.start = start; self.end = end; self.path = path }
    }

    private static let s = JavaText.s
    private static let w = JavaText.w

    // The agent names an inbox file by its stamp and the file's extension: one short lowercase word.
    private static let file = Rx(#"/(?:[^\#(s)]*?/)?([0-9]{8}-[0-9]{6}-[a-z0-9]{6}\.[a-z0-9]{1,8})(?!\.?[A-Za-z0-9_])"#)
    // A path of any extension but a secret's, or of a name the host shows without one, links:
    // anything else under a root is a download (the browser's types.ts). Either case of ASCII.
    private static let denied = JavaText.anyCase("keystore|tfstate|kdbx|ovpn|env|pem|key|crt|cer|der|p12|pfx|jks|asc|gpg|pgp")
    private static let name = JavaText.anyCase("containerfile|contributors|gnumakefile|jenkinsfile|vagrantfile|dockerfile|codeowners|changelog|makefile|rakefile|procfile|brewfile|gemfile|license|licence|changes|authors|copying|install|version|notice|readme|todo")
    private static let ext = #"\.(?!(?:\#(denied))(?!\.?[\#(w)/-]))[A-Za-z0-9_]{1,8}(?!\.?[\#(w)/-])"#
    private static let path = Rx(
        #"(?<![\#(w)./~-])(?:(?:~|\.{1,2})?(?:/[\#(w).@+-]+)+\#(ext)|(?:~|\.{1,2})?(?:/[\#(w).@+-]+)*/(?:\#(name))(?![\#(w)./-])|(?:[\#(w).@+-]+/)+[\#(w).@+-]+\#(ext)|(?:[\#(w).@+-]+/)+(?:\#(name))(?![\#(w)./-]))"#
    )
    private static let image = Rx(#"\.(\#(JavaText.anyCase("png|jpe?g|gif|webp")))$"#)

    /// The matches of `rx` in `line` with the columns they stand at.
    private static func spans(_ rx: Rx, _ line: String) -> [(start: Int, end: Int, match: Rx.Match)] {
        let u = line.unicodeScalars
        var out: [(start: Int, end: Int, match: Rx.Match)] = []
        var at = u.startIndex
        var col = 0
        for m in rx.findAll(line) {
            guard m.range.lowerBound >= at else { continue }
            let start = col + u.distance(from: at, to: m.range.lowerBound)
            let end = start + u.distance(from: m.range.lowerBound, to: m.range.upperBound)
            out.append((start, end, m))
            at = m.range.upperBound
            col = end
        }
        return out
    }

    public static func findFiles(_ line: String) -> [FileLink] {
        spans(file, line).map { FileLink(start: $0.start, end: $0.end, name: ($0.match.groups.count > 1 ? $0.match.groups[1] : nil) ?? "") }
    }

    public static func findPaths(_ line: String) -> [PathLink] {
        spans(path, line).map { PathLink(start: $0.start, end: $0.end, path: $0.match.value) }
    }

    /// Images show in the sheet; the rest goes to the system.
    public static func isImage(_ name: String) -> Bool { image.contains(name) }

    /// The inbox file, if any, that column `col` (0-based) falls in, outside a web address.
    public static func fileAt(_ line: String, col: Int) -> FileLink? {
        findFiles(line).first { col >= $0.start && col < $0.end && at(line, col: col) == nil }
    }

    /// The path, if any, that column `col` falls in, outside a web address and an inbox name.
    public static func pathAt(_ line: String, col: Int) -> PathLink? {
        findPaths(line).first { col >= $0.start && col < $0.end && at(line, col: col) == nil && fileAt(line, col: col) == nil }
    }

    // A run stops at blank space and at the quotes and brackets that wrap an address in
    // prose; punctuation at its end belongs to the sentence, except a closing bracket that
    // an opening one inside the address accounts for.
    private static let run = Rx(#"[hH][tT][tT][pP][sS]?://[^\#(s)\p{Z}<>"'`]+"#)
    private static let trailing = Set(".,;:!?)]}>'\"".unicodeScalars)
    private static let opens: [Unicode.Scalar: Unicode.Scalar] = [")": "(", "]": "[", "}": "{"]
    private static let opening = Set(opens.values)

    public static func find(_ line: String) -> [Link] {
        let u = Array(line.unicodeScalars)
        var out: [Link] = []
        for m in spans(run, line) {
            let start = m.start
            guard start >= 0, m.end <= u.count, start < m.end else { continue }
            // Past `http://` or `https://`.
            var body = start
            while body < m.end && u[body] != ":" { body += 1 }
            body += 3
            // What each kind of bracket has open in the run, kept as the end moves back, so a
            // long tail of brackets is one pass and not one per bracket.
            var depth: [Unicode.Scalar: Int] = [:]
            for i in start..<m.end {
                if let open = opens[u[i]] { depth[open, default: 0] -= 1 } else if opening.contains(u[i]) { depth[u[i], default: 0] += 1 }
            }
            var end = m.end
            while end > body {
                let c = u[end - 1]
                if !trailing.contains(c) { break }
                if let open = opens[c] {
                    if depth[open, default: 0] >= 0 { break }
                    depth[open, default: 0] += 1
                }
                end -= 1
            }
            if end > body { out.append(Link(start: start, end: end, href: JavaText.string(u[start..<end]))) }
        }
        return out
    }

    /// The link, if any, that column `col` (0-based) of `line` falls in.
    public static func at(_ line: String, col: Int) -> Link? { find(line).first { col >= $0.start && col < $0.end } }
}
