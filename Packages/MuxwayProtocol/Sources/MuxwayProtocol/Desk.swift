import Foundation

/// The desk: the view the owner's clients share, kept by the hub (`GET` and `PUT /v1/desk`).
/// `view` is `panes`, with the tiles in `panes`, the `focused` one, the `arrangement` (`row`,
/// `column`, `grid`, `main-left`, `main-top`, or `custom` with a `tree` and `weights`) and the
/// tab `order`; or `window`, with the `window` the window view shows; or `list`, nothing open
/// (the last tile minimised with no other pane awake). The minimised row is not the desk's: it
/// is the panes parked for later, which the listing carries (`later`).
/// `updated`, `by` and `rev` are the hub's: `rev` counts the writes and orders two desks.
public struct Desk: Equatable, Hashable, Sendable {
    public var view: String
    public var panes: [String]
    public var focused: String
    public var arrangement: String
    public var tree: WindowLayout.Node?
    public var weights: [String: [Double]]
    public var order: [String]
    public var window: String
    public var updated: Int64
    public var by: String
    public var rev: Int64

    public init(view: String = "panes", panes: [String] = [], focused: String = "", arrangement: String = "",
                tree: WindowLayout.Node? = nil, weights: [String: [Double]] = [:], order: [String] = [],
                window: String = "", updated: Int64 = 0, by: String = "", rev: Int64 = 0) {
        self.view = view; self.panes = panes; self.focused = focused; self.arrangement = arrangement
        self.tree = tree; self.weights = weights; self.order = order; self.window = window
        self.updated = updated; self.by = by; self.rev = rev
    }
}

public enum Desks {
    public static let arrangements = ["row", "column", "grid", "main-left", "main-top", "custom"]
    public static let maxPanes = 4
    public static let maxOrder = 64
    public static let maxKey = 16
    public static let maxBy = 64
    /// How long after the last change the view's desk is written, the web's.
    public static let debounceMs: Int64 = 500
    public static let maxDepth = 8
    /// How long after the view was last used another client's desk is not applied to it.
    public static let useMs: Int64 = 30_000

    /// How long another client's desk still waits before this view takes it: what is left of
    /// `useMs` since the view was last used at `usedAt`, nothing once it has passed or when the
    /// view was never used (0). A clock that went back holds for `useMs` at most.
    public static func holdMs(_ usedAt: Int64, now: Int64) -> Int64 {
        if usedAt <= 0 { return 0 }
        // Wrapping, as the other clients' arithmetic is: no clock value stops the app.
        return min(max(useMs &- (now &- usedAt), 0), useMs)
    }

    /// A tree as one line, the same for the same tree.
    private static func line(_ n: WindowLayout.Node) -> String {
        switch n {
        case .leaf(let index): return "Leaf(index=\(index))"
        case .split(let horizontal, let children, let key):
            return "Split(horizontal=\(horizontal), children=[\(children.map { line($0) }.joined(separator: ", "))], key=\(key))"
        }
    }

    /// What a desk says, without who and when: equal desks need no write and no following.
    public static func body(_ d: Desk) -> String {
        [
            d.view, d.panes.joined(separator: ","), d.focused, d.arrangement, d.tree.map { line($0) } ?? "",
            d.weights.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.map { "\($0)" }.joined(separator: ","))" }.joined(separator: ";"),
            d.order.joined(separator: ","), d.window,
        ].joined(separator: "\u{1f}")
    }

    public static func same(_ a: Desk?, b: Desk?) -> Bool {
        guard let a, let b else { return false }
        return body(a) == body(b)
    }

    /// A panes desk's tiles; nothing for a window desk or an empty one.
    public static func panesOf(_ d: Desk?) -> [String] {
        guard let d, d.view == "panes" else { return [] }
        return d.panes
    }

    /// Whether the desk opens anything: tiles, or a window.
    public static func holds(_ d: Desk?) -> Bool {
        if !panesOf(d).isEmpty { return true }
        guard let d else { return false }
        return d.view == "window" && !d.window.isEmpty
    }

    /// How a desk reads on its row, the web's words.
    public static func words(_ d: Desk?) -> String {
        guard let d else { return "desk" }
        if d.view == "window" && !d.window.isEmpty { return "desk · the window \(d.window)" }
        if d.view == "list" { return "desk · the list" }
        let n = panesOf(d).count
        if n == 0 { return "desk · empty" }
        var parts = ["\(n) pane\(n == 1 ? "" : "s")"]
        if !d.arrangement.isEmpty && n > 1 { parts.append(d.arrangement) }
        if !d.by.isEmpty { parts.append("by \(d.by)") }
        return "desk · \(parts.joined(separator: " · "))"
    }

    /// Whether a tree is well shaped for `n` tiles: splits of two to four children with keys of
    /// 1 to `maxKey` characters, nested at most `maxDepth` deep, and the leaves 0 until n, each once.
    public static func validTree(_ node: WindowLayout.Node, n: Int) -> Bool {
        var seen = Set<Int>()
        func walk(_ x: WindowLayout.Node, _ depth: Int) -> Bool {
            switch x {
            case .leaf(let index): return index >= 0 && index < n && seen.insert(index).inserted
            case .split(_, let children, let key):
                return depth <= maxDepth && (2...maxPanes).contains(children.count) && (1...maxKey).contains(key.utf16.count)
                    && children.allSatisfy { walk($0, depth + 1) }
            }
        }
        return walk(node, 0) && seen.count == n
    }

    /// Whether the weights are the hub's shape: 2 to 4 shares each strictly between 0 and 1, under keys of the bound, eight lists at most.
    public static func validWeights(_ w: [String: [Double]]) -> Bool {
        w.count <= maxPanes * 2 && w.allSatisfy { k, ws in
            (1...maxKey).contains(k.utf16.count) && (2...maxPanes).contains(ws.count) && ws.allSatisfy { $0 > 0 && $0 < 1 }
        }
    }
}
