import Foundation

/// Where the tiles stand in the pane view's area, in points, with iPhone Duo's fold respected.
///
/// The tree of splits and its shares are every client's (`Tiles`); this adds the one thing only a
/// folding screen has. The system reports the fold as a *division* region of the view: a strip
/// that is active while the device is partly folded and inactive when it lies flat. While it is
/// active the root's divider that runs along it sits on it, as wide as the strip, so no tile's
/// header or content lies in the curve. The shares themselves are never changed here: only the
/// frames are, so a share the owner dragged comes back the moment the device is flat again.
public enum TileLayout {
    /// The fold as the system reports it, in the coordinates of the tiles' area.
    public struct Fold: Equatable, Hashable, Sendable {
        public var frame: Tiles.Rect
        public var active: Bool
        public init(frame: Tiles.Rect, active: Bool) { self.frame = frame; self.active = active }

        /// A fold that runs from top to bottom divides left from right.
        public var vertical: Bool { frame.h >= frame.w }
    }

    public struct Placed: Equatable, Hashable, Sendable {
        /// The tile's frame in points.
        public var frame: Tiles.Rect
        /// Where an active fold crosses the tile's header, from the tile's own left edge: the
        /// header keeps its buttons out of this span. Nil when no fold crosses it.
        public var headerGap: ClosedRange<Double>?
        public init(frame: Tiles.Rect, headerGap: ClosedRange<Double>? = nil) { self.frame = frame; self.headerGap = headerGap }
    }

    /// The frames of the tiles of `node` in an area of `width` by `height` points.
    public static func place(_ node: WindowLayout.Node, weights: [String: [Double]], width: Double, height: Double, fold: Fold? = nil) -> [Int: Placed] {
        let unit = Tiles.rects(node, weights: weights)
        var out: [Int: Placed] = [:]
        guard width > 0, height > 0 else { return out }
        let fold = fold.flatMap { usable($0, width: width, height: height) }

        if let fold, case .split(let horizontal, let children, let key) = node, horizontal == fold.vertical, children.count > 1 {
            // The root's children run across the fold: one of its dividers goes onto it.
            let shares = normal(weights[key] ?? Tiles.equal(children.count), count: children.count)
            let total = horizontal ? width : height
            let lo = horizontal ? fold.frame.x : fold.frame.y
            let hi = lo + (horizontal ? fold.frame.w : fold.frame.h)
            let centre = (lo + hi) / 2 / total
            // The divider after child k; the one whose place is nearest the fold.
            var best = 0, bestGap = Double.infinity, at = 0.0
            for k in 0..<(children.count - 1) {
                at += shares[k]
                let gap = abs(at - centre)
                if gap < bestGap { bestGap = gap; best = k }
            }
            let before = shares[0...best].reduce(0, +), after = shares[(best + 1)...].reduce(0, +)
            var start = 0.0
            for (i, child) in children.enumerated() {
                let first = i <= best
                let side = first ? before : after
                let room = first ? lo : total - hi
                let origin = first ? 0 : hi
                let len = side > 0 ? shares[i] / side * room : 0
                let offset = origin + start
                start += len
                if i == best { start = 0 }
                // The child's own tiles, laid out inside its strip.
                let inner = Tiles.rects(child, weights: weights)
                for (index, r) in inner {
                    let frame = horizontal
                        ? Tiles.Rect(x: offset + r.x * len, y: r.y * height, w: r.w * len, h: r.h * height)
                        : Tiles.Rect(x: r.x * width, y: offset + r.y * len, w: r.w * width, h: r.h * len)
                    out[index] = Placed(frame: frame)
                }
            }
            return out
        }

        for (index, r) in unit {
            let frame = Tiles.Rect(x: r.x * width, y: r.y * height, w: r.w * width, h: r.h * height)
            var gap: ClosedRange<Double>?
            // A tile the fold crosses keeps its scrolling text across it; its header's buttons keep clear.
            if let fold, fold.vertical {
                let lo = max(fold.frame.x, frame.x), hi = min(fold.frame.x + fold.frame.w, frame.x + frame.w)
                if hi > lo && fold.frame.y <= frame.y + 1 { gap = (lo - frame.x)...(hi - frame.x) }
            }
            out[index] = Placed(frame: frame, headerGap: gap)
        }
        return out
    }

    /// Seated like a laptop: the fold lies across and is active. The tiles take what is above it
    /// and the deck (the parked row, the keys, the command row, the line) what is below: "a stable
    /// base". Nil when the screen is not folded that way, or a part would be too small to use.
    public static func seat(height: Double, fold: Fold?, least: Double = 120) -> (tiles: Double, deck: Double)? {
        guard let fold, fold.active, !fold.vertical else { return nil }
        let top = fold.frame.y, bottom = fold.frame.y + fold.frame.h
        guard top >= least, height - bottom >= least else { return nil }
        return (top, bottom)
    }

    /// The list beside the pane view, in a row `width` points wide: the list's width and the gap
    /// after it. Flat, the list has its usual width and a rule's point follows. Part-folded with
    /// the fold standing upright, the list takes the side before the fold and the gap is the
    /// fold, so the pane view begins after it and nothing of either lies in the curve; a side
    /// too narrow to use (`least`) leaves the fold to the tiles' own layout.
    public static func beside(width: Double, fold: Fold?, list: Double = 320, least: Double = 200) -> (list: Double, gap: Double) {
        if let fold, fold.active, fold.vertical, fold.frame.x >= least, width - (fold.frame.x + fold.frame.w) >= least {
            return (fold.frame.x, fold.frame.w)
        }
        return (min(list, max(width - least, 0)), 1)
    }

    /// An active fold that really lies inside the area; anything else is no fold.
    private static func usable(_ fold: Fold, width: Double, height: Double) -> Fold? {
        guard fold.active, fold.frame.w >= 0, fold.frame.h >= 0 else { return nil }
        if fold.vertical {
            guard fold.frame.x > 0, fold.frame.x + fold.frame.w < width else { return nil }
        } else {
            guard fold.frame.y > 0, fold.frame.y + fold.frame.h < height else { return nil }
        }
        return fold
    }

    private static func normal(_ shares: [Double], count: Int) -> [Double] {
        var s = Array(shares.prefix(count)).map { $0.isFinite && $0 > 0 ? $0 : 0 }
        while s.count < count { s.append(0) }
        let sum = s.reduce(0, +)
        return sum > 0 ? s.map { $0 / sum } : Tiles.equal(count)
    }

    /// A bar between two neighbours of a split, for dragging its shares: the split's key, how
    /// many children it has, the child before the bar, and where the bar lies in fractions of
    /// the area. `along` is the split's own length in fractions, which a drag's distance is of.
    public struct Handle: Equatable, Hashable, Sendable {
        public var key: String
        public var count: Int
        public var k: Int
        /// The split lays its children side by side, so the bar stands upright.
        public var horizontal: Bool
        /// The bar's line: `x` (or `y`) is its place, the other pair its extent.
        public var at: Double
        public var from: Double
        public var to: Double
        public var along: Double
    }

    public static func handles(_ node: WindowLayout.Node, weights: [String: [Double]]) -> [Handle] {
        var out: [Handle] = []
        func walk(_ n: WindowLayout.Node, _ r: Tiles.Rect) {
            guard case .split(let horizontal, let children, let key) = n else { return }
            let f = normal(weights[key] ?? Tiles.equal(children.count), count: children.count)
            var at = 0.0
            for (i, c) in children.enumerated() {
                let share = f[i]
                let child = horizontal ? Tiles.Rect(x: r.x + at * r.w, y: r.y, w: share * r.w, h: r.h)
                                       : Tiles.Rect(x: r.x, y: r.y + at * r.h, w: r.w, h: share * r.h)
                walk(c, child)
                at += share
                if i < children.count - 1 && !key.isEmpty {
                    out.append(horizontal
                        ? Handle(key: key, count: children.count, k: i, horizontal: true, at: r.x + at * r.w, from: r.y, to: r.y + r.h, along: r.w)
                        : Handle(key: key, count: children.count, k: i, horizontal: false, at: r.y + at * r.h, from: r.x, to: r.x + r.w, along: r.h))
                }
            }
        }
        walk(node, Tiles.Rect(x: 0, y: 0, w: 1, h: 1))
        return out
    }
}
