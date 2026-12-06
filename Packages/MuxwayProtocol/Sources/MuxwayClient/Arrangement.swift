import Foundation
import MuxwayProtocol

/// How several panes share the screen: a preset by count, or a tree made by hand (`custom`).
public enum Arrangement: String, CaseIterable, Sendable {
    case row, column, grid, mainLeft = "main-left", mainTop = "main-top", custom

    public var word: String { rawValue }

    /// The arrangement a desk names, when it is one of ours and fits `n` tiles; nil otherwise.
    public static func from(_ word: String, n: Int) -> Arrangement? {
        guard let a = Arrangement(rawValue: word) else { return nil }
        return a == .custom || options(n).contains(a) ? a : nil
    }

    /// Two panes split one way or the other; three and four add a main pane and, for four, a grid.
    public static func options(_ n: Int) -> [Arrangement] {
        if n <= 2 { return [.row, .column] }
        if n == 3 { return [.row, .column, .mainLeft, .mainTop] }
        return [.row, .column, .grid, .mainLeft, .mainTop]
    }

    /// The next preset; from a made tree, the first.
    public func next(_ n: Int) -> Arrangement {
        let all = Arrangement.options(n)
        guard let i = all.firstIndex(of: self) else { return all[0] }
        return all[(i + 1) % all.count]
    }

    /// The arrangement as the tree of splits, its leaves the tile indexes, every split keyed.
    public func tree(_ n: Int) -> WindowLayout.Node {
        let all: [WindowLayout.Node] = (0..<max(n, 0)).map { .leaf(index: $0) }
        func split(_ horizontal: Bool, _ kids: [WindowLayout.Node]) -> WindowLayout.Node {
            kids.count == 1 ? kids[0] : .split(horizontal: horizontal, children: kids)
        }
        if n <= 1 { return all.first ?? .leaf(index: 0) }
        let node: WindowLayout.Node
        switch self {
        case .row, .custom: node = split(true, all)
        case .column: node = split(false, all)
        case .mainLeft: node = split(true, [all[0], split(false, Array(all.dropFirst()))])
        case .mainTop: node = split(false, [all[0], split(true, Array(all.dropFirst()))])
        case .grid: node = split(false, [split(true, Array(all.prefix((n + 1) / 2))), split(true, Array(all.dropFirst((n + 1) / 2)))])
        }
        return Tiles.relabel(node)
    }
}
