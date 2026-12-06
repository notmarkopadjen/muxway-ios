import Foundation

/// The tiles' arrangement as a tree of splits, each with a key its shares are kept under, as
/// the browser has it: a header or a tab dropped on a tile's middle swaps the two, on its edge
/// splits that tile's place, on a divider lays the pane across that split, a leaf the tree lacks
/// coming in where the drop says; a closed tile is pruned; the host's layout of a window becomes
/// the tree when the tiles are its panes.
public enum Tiles {
    public static let floor = 0.15

    public enum Zone: Equatable, Hashable, Sendable { case swap, top, bottom, left, right }

    public struct Rect: Equatable, Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var w: Double
        public var h: Double
        public init(x: Double, y: Double, w: Double, h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }
    }

    public struct FromHost: Equatable, Hashable, Sendable {
        public var node: WindowLayout.Node
        public var weights: [String: [Double]]
        public init(node: WindowLayout.Node, weights: [String: [Double]]) { self.node = node; self.weights = weights }
    }

    public static func equal(_ n: Int) -> [Double] { n > 0 ? Array(repeating: 1.0 / Double(n), count: n) : [] }

    /// Where on a tile a dragged header lands: its middle swaps, a part near an edge splits that way.
    public static func zoneAt(_ x: Double, y: Double) -> Zone {
        if x > 1.0 / 3 && x < 2.0 / 3 && y > 1.0 / 3 && y < 2.0 / 3 { return .swap }
        let edges: [(Zone, Double)] = [(.top, y), (.bottom, 1 - y), (.left, x), (.right, 1 - x)]
        var best = edges[0]
        for e in edges.dropFirst() where e.1 < best.1 { best = e }
        return best.0
    }

    /// Keys by place in the tree, so a made tree's shares have names.
    public static func relabel(_ node: WindowLayout.Node, key: String = "r") -> WindowLayout.Node {
        switch node {
        case .leaf: return node
        case .split(let horizontal, let children, _):
            return .split(horizontal: horizontal, children: children.enumerated().map { relabel($0.element, key: "\(key).\($0.offset)") }, key: key)
        }
    }

    /// The children with every split that runs `horizontal`'s way taken apart into its own.
    private static func joined(_ kids: [WindowLayout.Node], _ horizontal: Bool) -> [WindowLayout.Node] {
        kids.flatMap { c -> [WindowLayout.Node] in
            if case .split(let h, let children, _) = c, h == horizontal { return children }
            return [c]
        }
    }

    // Takes leaf `at` out; a split left with one child gives way to it, and one that runs the
    // same way as its parent joins it.
    private static func without(_ node: WindowLayout.Node, _ at: Int) -> WindowLayout.Node? {
        switch node {
        case .leaf(let index): return index == at ? nil : node
        case .split(let horizontal, let children, let key):
            let kept = children.compactMap { without($0, at) }
            if kept.isEmpty { return nil }
            if kept.count == 1 { return kept[0] }
            return .split(horizontal: horizontal, children: joined(kept, horizontal), key: key)
        }
    }

    /// A split inside one that runs the same way joins it.
    private static func flatten(_ node: WindowLayout.Node) -> WindowLayout.Node {
        switch node {
        case .leaf: return node
        case .split(let horizontal, let children, let key):
            return .split(horizontal: horizontal, children: joined(children.map { flatten($0) }, horizontal), key: key)
        }
    }

    /// Drops tile `from` onto an edge of tile `to`: `to`'s place splits, the dragged tile on that side; its old place closes up.
    public static func dropOn(_ node: WindowLayout.Node, from: Int, to: Int, zone: Zone) -> WindowLayout.Node {
        if from == to || zone == .swap { return node }
        let rest = without(node, from) ?? .leaf(index: to)
        let horizontal = zone == .left || zone == .right
        let first = zone == .top || zone == .left
        func put(_ n: WindowLayout.Node) -> WindowLayout.Node {
            switch n {
            case .leaf(let index):
                return index == to ? .split(horizontal: horizontal, children: first ? [.leaf(index: from), n] : [n, .leaf(index: from)]) : n
            case .split(let h, let children, let key):
                return .split(horizontal: h, children: children.map { put($0) }, key: key)
            }
        }
        return relabel(flatten(put(rest)))
    }

    /// Takes tile `at` out for good: the tiles after it move up one.
    public static func prune(_ node: WindowLayout.Node, at: Int) -> WindowLayout.Node {
        func shift(_ n: WindowLayout.Node) -> WindowLayout.Node {
            switch n {
            case .leaf(let index): return index > at ? .leaf(index: index - 1) : n
            case .split(let h, let children, let key): return .split(horizontal: h, children: children.map { shift($0) }, key: key)
            }
        }
        return relabel(shift(without(node, at) ?? .leaf(index: 0)))
    }

    /// Moves `delta` of the whole between children `k` and k+1, keeping each at least the floor.
    public static func drag(_ weights: [Double], k: Int, delta: Double) -> [Double] {
        var w = weights
        if k < 0 || k + 1 >= w.count { return w }
        let move = min(max(delta, -(w[k] - floor)), w[k + 1] - floor)
        w[k] += move
        w[k + 1] -= move
        return w
    }

    /// Same splits with the same tiles in the same places, shares aside.
    public static func sameTree(_ a: WindowLayout.Node, b: WindowLayout.Node) -> Bool {
        switch (a, b) {
        case (.leaf(let x), .leaf(let y)): return x == y
        case (.split(let ah, let ac, _), .split(let bh, let bc, _)):
            return ah == bh && ac.count == bc.count && ac.indices.allSatisfy { sameTree(ac[$0], b: bc[$0]) }
        default: return false
        }
    }

    /// Whether every split of `node` has shares within `by` of the other's.
    public static func nearWeights(_ node: WindowLayout.Node, a: [String: [Double]], b: [String: [Double]], by: Double) -> Bool {
        guard case .split(_, let children, let key) = node else { return true }
        let n = children.count
        let wa = a[key] ?? equal(n)
        let wb = b[key] ?? equal(n)
        return wa.indices.allSatisfy { abs(wa[$0] - ($0 < wb.count ? wb[$0] : 0)) <= by } && children.allSatisfy { nearWeights($0, a: a, b: b, by: by) }
    }

    /// Lays tile `at` across the place of the split keyed `key`: its old place closes up and the
    /// split's place is wrapped in a split, stacked (`horizontal` false, the tile the whole width)
    /// or side by side, with the tile first or last.
    public static func across(_ node: WindowLayout.Node, at: Int, key: String, horizontal: Bool, first: Bool) -> WindowLayout.Node {
        let gone = -1
        func mark(_ n: WindowLayout.Node) -> WindowLayout.Node {
            switch n {
            case .leaf(let index): return index == at ? .leaf(index: gone) : n
            case .split(let h, let children, let k): return .split(horizontal: h, children: children.map { mark($0) }, key: k)
            }
        }
        var found = false
        func put(_ n: WindowLayout.Node) -> WindowLayout.Node {
            guard case .split(let h, let children, let k) = n else { return n }
            if k == key && !found {
                found = true
                let rest = without(n, gone) ?? n
                return .split(horizontal: horizontal, children: first ? [.leaf(index: at), rest] : [rest, .leaf(index: at)])
            }
            return .split(horizontal: h, children: children.map { put($0) }, key: k)
        }
        let made = put(mark(node))
        if !found { return node }
        return relabel(flatten(without(made, gone) ?? .leaf(index: at)))
    }

    /// Whether tile `at` already lies across the whole view: a leaf of the root split, which runs `horizontal`.
    public static func isAcross(_ node: WindowLayout.Node, at: Int, horizontal: Bool) -> Bool {
        guard case .split(let h, let children, _) = node, h == horizontal else { return false }
        return children.contains(.leaf(index: at))
    }

    /// Where each tile is in the area, in fractions of it. A share the weights lack is nothing.
    public static func rects(_ node: WindowLayout.Node, weights: [String: [Double]]) -> [Int: Rect] {
        var out: [Int: Rect] = [:]
        func walk(_ n: WindowLayout.Node, _ r: Rect) {
            switch n {
            case .leaf(let index): out[index] = r
            case .split(let horizontal, let children, let key):
                let f = weights[key] ?? equal(children.count)
                var at = 0.0
                for (i, c) in children.enumerated() {
                    let share = i < f.count ? f[i] : 0
                    walk(c, horizontal ? Rect(x: r.x + at * r.w, y: r.y, w: share * r.w, h: r.h) : Rect(x: r.x, y: r.y + at * r.h, w: r.w, h: share * r.h))
                    at += share
                }
            }
        }
        walk(node, Rect(x: 0, y: 0, w: 1, h: 1))
        return out
    }

    public static func rootKey(_ node: WindowLayout.Node) -> String? {
        if case .split(_, _, let key) = node { return key }
        return nil
    }

    public static func leaves(_ node: WindowLayout.Node) -> [Int] {
        switch node {
        case .leaf(let index): return [index]
        case .split(_, let children, _): return children.flatMap { leaves($0) }
        }
    }

    // Shares of a split taken from the host. Children within a cell of one another are equal
    // shares: the host could not split its cells more evenly.
    private static func evenShares(_ s: WindowLayout.Host.Split) -> [Double] {
        let sizes = s.children.map { s.horizontal ? $0.w : $0.h }
        guard let most = sizes.max(), let least = sizes.min() else { return [] }
        if most - least <= 1 { return equal(sizes.count) }
        let total = max(sizes.reduce(0, +), 1)
        return sizes.map { Double($0) / Double(total) }
    }

    /// The host's layout of a window as the tiles' tree, when the tiles (`ids`) are its panes; nil when it names another pane.
    public static func fromHost(_ layout: String, ids: [String]) -> FromHost? {
        guard let root = WindowLayout.parse(layout) else { return nil }
        var weights: [String: [Double]] = [:]
        func walk(_ h: WindowLayout.Host, _ key: String) -> WindowLayout.Node? {
            switch h {
            case .pane(let p):
                return ids.firstIndex(of: p.id).map { .leaf(index: $0) }
            case .split(let s):
                var kids: [WindowLayout.Node] = []
                for (i, c) in s.children.enumerated() {
                    guard let kid = walk(c, "\(key).\(i)") else { return nil }
                    kids.append(kid)
                }
                weights[key] = evenShares(s)
                return .split(horizontal: s.horizontal, children: kids, key: key)
            }
        }
        guard let node = walk(root, "r") else { return nil }
        if leaves(node).count != ids.count { return nil }
        return FromHost(node: node, weights: weights)
    }

    /// A share as the units of a thousand it takes, one at least.
    private static func units(_ share: Double) -> Int {
        let v = (share * 1000).rounded()
        return v.isFinite ? Int(min(max(v, 1), Double(Int32.max))) : 1
    }

    /// The tree with its shares as a tmux layout the host scales to the window's size: only the
    /// proportions matter, so each split hands its children a thousand units. Throws
    /// `WindowLayout.Invalid` for an id that is not a pane's, or a tile `ids` lacks.
    public static func layoutFor(_ node: WindowLayout.Node, weights: [String: [Double]], ids: [String]) throws -> String {
        guard ids.allSatisfy({ WindowLayout.paneId.matches($0) }) else { throw WindowLayout.Invalid(what: "pane id") }
        func cell(_ n: WindowLayout.Node, _ w: Int, _ h: Int) throws -> String {
            switch n {
            case .leaf(let index):
                guard ids.indices.contains(index) else { throw WindowLayout.Invalid(what: "index") }
                return "\(w)x\(h),0,0,\(ids[index].dropFirst())"
            case .split(let horizontal, let children, let key):
                let f = weights[key] ?? equal(children.count)
                var parts: [String] = []
                for (i, c) in children.enumerated() {
                    let size = units(i < f.count ? f[i] : 0)
                    parts.append(horizontal ? try cell(c, size, h) : try cell(c, w, size))
                }
                return "\(w)x\(h),0,0\(horizontal ? "{" : "[")\(parts.joined(separator: ","))\(horizontal ? "}" : "]")"
            }
        }
        let body = try cell(node, 1000, 1000)
        return "\(WindowLayout.checksum(body)),\(body)"
    }
}
