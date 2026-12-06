import Foundation

/// One changed path of the repository, as `GET …/git` lists it; `from` only on a rename.
public struct Change: Equatable, Hashable, Sendable {
    public var path: String
    public var kind: String
    public var staged: Bool
    public var from: String
    public init(path: String, kind: String, staged: Bool = false, from: String = "") {
        self.path = path; self.kind = kind; self.staged = staged; self.from = from
    }

    /// The name in the tree: the last part of the path.
    public var name: String { JavaText.afterLast(path, "/") }
}

/// Git's view of the pane's repository: its root, branch, distance from the upstream and changes.
public struct ChangeSet: Equatable, Hashable, Sendable {
    public var root: String
    public var branch: String
    public var ahead: Int
    public var behind: Int
    public var truncated: Bool
    public var entries: [Change]
    public init(root: String, branch: String, ahead: Int, behind: Int, truncated: Bool, entries: [Change]) {
        self.root = root; self.branch = branch; self.ahead = ahead; self.behind = behind
        self.truncated = truncated; self.entries = entries
    }

    public var repo: String { JavaText.afterLast(root, "/") }
}

/// One change's diff against the last commit; `binary` when git has no text, `cut` past a MiB.
public struct Diff: Equatable, Hashable, Sendable {
    public var diff: String
    public var binary: Bool
    public var cut: Bool
    public init(diff: String, binary: Bool, cut: Bool) { self.diff = diff; self.binary = binary; self.cut = cut }
}

/// The changes sheet's tree: the changed paths laid out by directory, directories first, each
/// sorted by name; and the marks and counts its bar and rows show. The browser's `changes.ts`.
public enum Changes {
    /// A directory of the tree; `count` is how many changes lie below, for a folded row.
    public final class Dir {
        public let name: String
        public let path: String
        public var dirs: [Dir] = []
        public var files: [Change] = []
        public var count = 0
        public init(name: String, path: String) { self.name = name; self.path = path }
    }

    public static let kinds: Set<String> = ["added", "modified", "deleted", "renamed", "untracked", "conflict"]

    public static func tree(_ entries: [Change]) -> Dir {
        let root = Dir(name: "", path: "")
        for e in entries {
            let parts = JavaText.split(e.path, "/")
            var dir = root
            dir.count += 1
            for i in 0..<(parts.count - 1) {
                let name = parts[i]
                let next: Dir
                if let have = dir.dirs.first(where: { $0.name == name }) {
                    next = have
                } else {
                    next = Dir(name: name, path: parts[0...i].joined(separator: "/"))
                    dir.dirs.append(next)
                }
                next.count += 1
                dir = next
            }
            dir.files.append(e)
        }
        sort(root)
        return root
    }

    // A loop over a list of its own, not a call per level: a path is as deep as a hub cares to send it.
    private static func sort(_ root: Dir) {
        var todo = [root]
        while let dir = todo.popLast() {
            dir.dirs = JavaText.sorted(dir.dirs) { JavaText.less($0.name, $1.name) }
            dir.files = JavaText.sorted(dir.files) { JavaText.less($0.path, $1.path) }
            todo.append(contentsOf: dir.dirs)
        }
    }

    public static func mark(_ kind: String) -> String {
        switch kind {
        case "added", "untracked": return "+"
        case "modified": return "~"
        case "renamed": return "→"
        case "deleted": return "−"
        case "conflict": return "!"
        default: return "?"
        }
    }

    public struct Counts: Equatable, Hashable, Sendable {
        public var added: Int
        public var changed: Int
        public var deleted: Int
        public var conflict: Int
        public init(added: Int, changed: Int, deleted: Int, conflict: Int) {
            self.added = added; self.changed = changed; self.deleted = deleted; self.conflict = conflict
        }

        public var clean: Bool { added + changed + deleted + conflict == 0 }
    }

    public static func counts(_ entries: [Change]) -> Counts {
        var added = 0, changed = 0, deleted = 0, conflict = 0
        for e in entries {
            switch e.kind {
            case "added", "untracked": added += 1
            case "deleted": deleted += 1
            case "conflict": conflict += 1
            default: changed += 1
            }
        }
        return Counts(added: added, changed: changed, deleted: deleted, conflict: conflict)
    }

    /// The bar's summary: the counts that are not zero, in their marks; `✓` when clean.
    public static func summary(_ c: Counts) -> String {
        var parts: [String] = []
        if c.added > 0 { parts.append("+\(c.added)") }
        if c.changed > 0 { parts.append("~\(c.changed)") }
        if c.deleted > 0 { parts.append("−\(c.deleted)") }
        if c.conflict > 0 { parts.append("!\(c.conflict)") }
        return parts.isEmpty ? "✓" : parts.joined(separator: " ")
    }

    /// What the file sheet opens for a change: its diff, the file, or both, the first one first.
    public static func views(_ kind: String) -> [String] {
        switch kind {
        case "untracked": return ["file"]
        case "deleted": return ["diff"]
        default: return ["diff", "file"]
        }
    }

    /// A diff row's kind: `+` added, `-` removed, `@` a hunk header, `h` a file header, ` ` context.
    public static func rowKind(_ line: String) -> Character {
        if JavaText.starts(line, "+++") || JavaText.starts(line, "---") { return "h" }
        if JavaText.starts(line, "+") { return "+" }
        if JavaText.starts(line, "-") { return "-" }
        if JavaText.starts(line, "@@") { return "@" }
        if header.contains(line) { return "h" }
        return " "
    }

    private static let header = Rx("^(diff |index |similarity |rename |new file|deleted file|old mode|new mode|Binary files)")

    /// Whether a path may be asked for: as the status listed it, at most 1024 bytes, no control characters.
    public static func askable(_ path: String) -> Bool {
        !path.isEmpty && path.utf8.count <= 1024 && !path.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7f }
    }
}
