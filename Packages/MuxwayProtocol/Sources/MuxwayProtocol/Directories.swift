import Foundation

/// A pane's directory on its row of the list: how the path is shortened, how wide the column
/// is that holds it, and what the filter reads. The list is not grouped by directory (the
/// core's `docs/ui-guideline.md` §1.3, decided by the owner on 2026-12-22): every row says its
/// own. A port of the web client's `term/projects.ts`.
public enum Directories {
    /// The widest a directory column gets on a phone, in characters: the last-segment form.
    public static let widest = 14

    /// The host user's home, as far as a path says: the hub tells a client no home directory,
    /// so this is what a path of the usual shape carries. Drawing only: the colour is of the
    /// whole path, never of this.
    public static func home(of path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, parts[0].isEmpty else { return nil }
        if parts[1] == "root" { return "/root" }
        if (parts[1] == "home" || parts[1] == "Users") && parts.count >= 3 && !parts[2].isEmpty { return "/\(parts[1])/\(parts[2])" }
        return nil
    }

    /// How a directory reads on a row: `~` for the home directory, the last `segments` when it
    /// is longer. A phone's row takes one segment; the whole path is in the name sheet.
    public static func short(_ path: String, segments: Int = 1) -> String {
        var p = Colours.normalise(path)
        if let home = home(of: p) { p = "~" + p.dropFirst(home.count) }
        let parts = p.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.count <= segments + 1 { return p }
        return (p.hasPrefix("~") ? "~/…/" : "…/") + parts.suffix(segments).joined(separator: "/")
    }

    /// The width of a host's directory column: its longest directory as a row draws it, `widest`
    /// at most; 0 where no pane has a directory, so a reader's list has no empty column.
    public static func column(_ cwds: [String?]) -> Int {
        min(cwds.compactMap { $0 }.map { short($0).count }.max() ?? 0, widest)
    }

    /// A row's cell of the column: the directory as `short` draws it, cut with `…` or filled
    /// with blanks to `width` characters; all blanks for a pane with no directory.
    public static func cell(_ cwd: String?, width: Int) -> String {
        guard width > 0 else { return "" }
        let s = cwd.map { short($0) } ?? ""
        if s.count > width { return String(s.prefix(width - 1)) + "…" }
        return s + String(repeating: " ", count: width - s.count)
    }

    /// Whether the list's filter leaves a pane in: its name, its place or its directory, the
    /// whole path, holds what was typed. A path narrows the list to one project.
    public static func matches(_ p: Pane, filter: String) -> Bool {
        let f = filter.trimmingCharacters(in: .whitespaces).lowercased()
        return f.isEmpty || p.name.lowercased().contains(f) || p.place.lowercased().contains(f)
            || (p.cwd?.lowercased().contains(f) ?? false)
    }
}
