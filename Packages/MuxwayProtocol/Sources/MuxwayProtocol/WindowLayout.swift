import Foundation

/// The tiles' arrangement as a tmux layout for their window, when the open tiles are every pane
/// of it: a checksum, then cells `WxH,X,Y` that are a pane (`,id`) or a split with children in
/// `{...}` (side by side) or `[...]` (stacked). Sizes are exact, each pane as many cells as its
/// tile holds, so no pane is given rows its tile cannot show. The browser builds the same.
public enum WindowLayout {
    /// A tile by index, or a split of tiles side by side (`horizontal`) or stacked; a split's `key` names its shares.
    public indirect enum Node: Equatable, Hashable, Sendable {
        case leaf(index: Int)
        case split(horizontal: Bool, children: [Node], key: String = "")
    }

    /// A host's layout as tmux wrote it: cells with their sizes and places, panes by id.
    public enum Host: Equatable, Hashable, Sendable {
        case pane(Pane)
        case split(Split)

        public struct Pane: Equatable, Hashable, Sendable {
            public var id: String
            public var w: Int
            public var h: Int
            public var x: Int
            public var y: Int
            public init(id: String, w: Int, h: Int, x: Int, y: Int) {
                self.id = id; self.w = w; self.h = h; self.x = x; self.y = y
            }
        }

        public struct Split: Equatable, Hashable, Sendable {
            public var horizontal: Bool
            public var w: Int
            public var h: Int
            public var x: Int
            public var y: Int
            public var children: [Host]
            public init(horizontal: Bool, w: Int, h: Int, x: Int, y: Int, children: [Host]) {
                self.horizontal = horizontal; self.w = w; self.h = h; self.x = x; self.y = y; self.children = children
            }
        }

        public var w: Int {
            switch self {
            case .pane(let p): return p.w
            case .split(let s): return s.w
            }
        }

        public var h: Int {
            switch self {
            case .pane(let p): return p.h
            case .split(let s): return s.h
            }
        }
    }

    /// What `exact` and `Tiles.layoutFor` refuse: a pane id that is not tmux's (`pane id`), or a
    /// tree that names a tile the lists do not have (`index`).
    public struct Invalid: Error, Equatable, Sendable {
        public let what: String
        public init(what: String) { self.what = what }
    }

    /// A decimal digit of the first plane, as the other clients' parsers take one.
    private static func digit(_ c: Unicode.Scalar) -> Int? {
        if c.value >= 0x30 && c.value <= 0x39 { return Int(c.value) - 0x30 }
        guard c.value > 0x7f, c.value < 0x10000, c.properties.generalCategory == .decimalNumber,
              let v = c.properties.numericValue, v >= 0, v <= 9 else { return nil }
        return Int(v)
    }

    /// tmux's layout string as a tree, or nil when it is not one.
    public static func parse(_ layout: String) -> Host? {
        let all = Array(layout.unicodeScalars)
        guard let comma = all.firstIndex(of: ","), layout.utf16.count <= maxBytes else { return nil }
        let s = Array(all[(comma + 1)...])
        var i = 0
        func number() -> Int? {
            let start = i
            var v = 0
            while i < s.count, let d = digit(s[i]) {
                if i - start < 9 { v = v * 10 + d }
                i += 1
            }
            return i == start || i - start > 9 ? nil : v
        }
        func take(_ c: Unicode.Scalar) -> Bool {
            if i < s.count && s[i] == c { i += 1; return true }
            return false
        }
        func cell() -> Host? {
            guard let w = number(), take("x"), let h = number(), take(","), let x = number(), take(","), let y = number() else { return nil }
            let open: Unicode.Scalar? = i < s.count ? s[i] : nil
            if open == "{" || open == "[" {
                i += 1
                var kids: [Host] = []
                guard let first = cell() else { return nil }
                kids.append(first)
                while take(",") {
                    guard let next = cell() else { return nil }
                    kids.append(next)
                }
                if !take(open == "{" ? "}" : "]") { return nil }
                return .split(Host.Split(horizontal: open == "{", w: w, h: h, x: x, y: y, children: kids))
            }
            guard take(","), let id = number() else { return nil }
            return .pane(Host.Pane(id: "%\(id)", w: w, h: h, x: x, y: y))
        }
        guard let root = cell() else { return nil }
        return i == s.count ? root : nil
    }

    public static func panes(_ h: Host) -> [Host.Pane] {
        switch h {
        case .pane(let p): return [p]
        case .split(let s): return s.children.flatMap { panes($0) }
        }
    }

    public struct Size: Equatable, Hashable, Sendable {
        public var cols: Int
        public var rows: Int
        public init(cols: Int, rows: Int) { self.cols = cols; self.rows = rows }
    }

    /// The window's size and layout, and the cells each tile's pane was given, by tile index.
    public struct Exact: Equatable, Hashable, Sendable {
        public var cols: Int
        public var rows: Int
        public var layout: String
        public var sizes: [Size]
        public init(cols: Int, rows: Int, layout: String, sizes: [Size]) {
            self.cols = cols; self.rows = rows; self.layout = layout; self.sizes = sizes
        }
    }

    /// The hub takes a layout of at most this many bytes.
    public static let maxBytes = 2048

    /// A pane id as tmux names it.
    public static let paneId = Rx("^%[0-9]+$")

    /// tmux's checksum over a layout body: a rotating 16-bit sum.
    public static func checksum(_ body: String) -> String {
        var c = 0
        for ch in body.utf16 {
            c = ((c >> 1) + ((c & 1) << 15)) & 0xffff
            c = (c + Int(ch)) & 0xffff
        }
        let hex = String(c, radix: 16)
        return String(repeating: "0", count: max(0, 4 - hex.count)) + hex
    }

    /// The tiles along the bottom of the view: every tile of a row, the last of a stack.
    public static func bottomLeaves(_ node: Node) -> [Int] {
        switch node {
        case .leaf(let index): return [index]
        case .split(let horizontal, let children, _):
            if horizontal { return children.flatMap { bottomLeaves($0) } }
            return children.last.map { bottomLeaves($0) } ?? []
        }
    }

    /// The layout for `node` with `sizes` per tile index and `ids` the panes' ids in the same
    /// order. A split side by side is as wide as its children together with a divider between
    /// each two and as tall as the shortest; stacked, as tall as its children together and as
    /// wide as the narrowest. The window's size is the root's. Throws `Invalid` for an id that
    /// is not a pane's, or a tile the lists lack.
    public static func exact(_ node: Node, sizes: [Size], ids: [String]) throws -> Exact {
        guard ids.allSatisfy({ paneId.matches($0) }) else { throw Invalid(what: "pane id") }
        var given: [Int: Size] = [:]
        func natural(_ n: Node) throws -> Size {
            switch n {
            case .leaf(let index):
                guard sizes.indices.contains(index) else { throw Invalid(what: "index") }
                return sizes[index]
            case .split(let horizontal, let children, _):
                let kids = try children.map { try natural($0) }
                let gaps = kids.count - 1
                if horizontal { return Size(cols: kids.reduce(0) { $0 + $1.cols } + gaps, rows: kids.map(\.rows).min() ?? 0) }
                return Size(cols: kids.map(\.cols).min() ?? 0, rows: kids.reduce(0) { $0 + $1.rows } + gaps)
            }
        }
        func cell(_ n: Node, _ w: Int, _ h: Int) throws -> String {
            switch n {
            case .leaf(let index):
                guard ids.indices.contains(index) else { throw Invalid(what: "index") }
                given[index] = Size(cols: w, rows: h)
                return "\(w)x\(h),0,0,\(ids[index].dropFirst())"
            case .split(let horizontal, let children, _):
                let kids = try children.map { try natural($0) }
                let gaps = kids.count - 1
                var parts: [String] = []
                if horizontal {
                    for (i, cw) in shares(kids.map(\.cols), w - gaps).enumerated() { parts.append(try cell(children[i], cw, h)) }
                } else {
                    for (i, ch) in shares(kids.map(\.rows), h - gaps).enumerated() { parts.append(try cell(children[i], w, ch)) }
                }
                return "\(w)x\(h),0,0\(horizontal ? "{" : "[")\(parts.joined(separator: ","))\(horizontal ? "}" : "]")"
            }
        }
        let root = try natural(node)
        let body = try cell(node, root.cols, root.rows)
        return Exact(cols: root.cols, rows: root.rows, layout: "\(checksum(body)),\(body)", sizes: sizes.indices.map { given[$0] ?? sizes[$0] })
    }

    /// Whole shares of `total` in the proportions of `wants`, summing to it, each at least one.
    private static func shares(_ wants: [Int], _ total: Int) -> [Int] {
        if wants.isEmpty { return [] }
        let sum = max(wants.reduce(0, +), 1)
        var out = wants.map { max(1, $0 * total / sum) }
        var left = total - out.reduce(0, +)
        var i = 0
        while left > 0 { out[i] += 1; left -= 1; i = (i + 1) % out.count }
        i = 0
        while left < 0 && i < out.count { if out[i] > 1 { out[i] -= 1; left += 1 } else { i += 1 } }
        return out
    }
}
