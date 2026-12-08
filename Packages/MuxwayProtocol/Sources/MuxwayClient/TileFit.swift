import Foundation
import MuxwayProtocol

/// Tiles that are panes of one tmux window share one fit, because two fits on one row can only
/// undo each other: the focused tile's pane fits, or the first of them when the focus is in
/// another window; the rest are held. When the open tiles are every pane of one window, the
/// window fits as one, laid out as the tiles are, and no tile is held.
public enum TileFit {
    /// The window a pane's key belongs to: hub, host, session and window, without the pane.
    public static func windowOf(_ key: String) -> String {
        guard let dot = key.lastIndex(of: ".") else { return key }
        return String(key[..<dot])
    }

    public static func held(_ open: [String], focused: String, windowOf: (String) -> String = TileFit.windowOf) -> Set<String> {
        var out = Set<String>()
        var seen: [String] = []
        for w in open.map(windowOf) where !seen.contains(w) { seen.append(w) }
        for window in seen {
            let mates = open.filter { windowOf($0) == window }
            if mates.count < 2 { continue }
            let lead = mates.contains(focused) ? focused : mates[0]
            out.formUnion(mates.filter { $0 != lead })
        }
        return out
    }

    /// The panes' ids in tile order when `open` (two or more) are exactly the panes of one window
    /// in `panes`; nil otherwise. Sizing such a window needs one writable pane, moving its panes
    /// every one (`movable`).
    public static func oneWindow(_ open: [String], panes: [Pane], windowOf: (String) -> String = TileFit.windowOf) -> [String]? {
        if open.count < 2 { return nil }
        let window = windowOf(open[0])
        let mates = panes.filter { windowOf($0.key) == window }
        if mates.count != open.count { return nil }
        var ids: [String] = []
        for k in open {
            guard let p = mates.first(where: { $0.key == k }), WindowLayout.paneId.matches(p.paneId) else { return nil }
            ids.append(p.paneId)
        }
        return ids
    }

    public static func movable(_ open: [String], panes: [Pane]) -> Bool {
        open.allSatisfy { k in panes.first { $0.key == k }?.writable == true }
    }

    /// Whether a writable pane's tile is held, the host not having kept this phone's size.
    /// `said` is the host's own word on the last fit's answer and settles it alone. Without it
    /// the sizes are compared: a tile another tile of the window carries the fit for (`shared`)
    /// is held; one of a window fitted as one (`windowFit`) when its pane is not the share
    /// `expected`; any other when the pane is not the size last asked for (`fitKey`).
    public static func heldSize(shared: Bool, said: Bool, windowFit: Bool, expected: WindowLayout.Size?, width: Int, height: Int, fitKey: String) -> Bool {
        if shared || said { return true }
        if windowFit { return expected.map { width != $0.cols || height != $0.rows } ?? false }
        let asked = fitKey.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        return !fitKey.isEmpty && asked != "\(width)x\(height)"
    }

    /// The tiles a zoom out of the pane at `focused`, shown alone, opens: the tiles the zoom came
    /// from (`saved`) when it was one of them, else the panes of its window in the listing's
    /// order, `max` at most. Parked panes stay in the minimised row. Nil when nothing would open beside it.
    public static func zoomOut(_ focused: String, saved: [String]?, panes: [Pane], max: Int, windowOf: (String) -> String = TileFit.windowOf) -> [String]? {
        let parked = Set(panes.filter { $0.later && $0.key != focused }.map(\.key))
        if let saved, saved.contains(focused) {
            let back = saved.filter { !parked.contains($0) }
            if back.count > 1 { return back }
        }
        let mates = Array(panes.filter { $0.key != focused && !parked.contains($0.key) && windowOf($0.key) == windowOf(focused) }.map(\.key).prefix(max - 1))
        if mates.isEmpty { return nil }
        return panes.map(\.key).filter { $0 == focused || mates.contains($0) }
    }

    /// Whether the pane at `key` has siblings in its tmux window: another listed pane of the
    /// window, or the window's layout in the listing naming more than one pane.
    public static func siblings(_ key: String, panes: [Pane], windowOf: (String) -> String = TileFit.windowOf) -> Bool {
        if panes.contains(where: { $0.key != key && windowOf($0.key) == windowOf(key) }) { return true }
        guard let layout = panes.first(where: { $0.key == key })?.windowLayout, !layout.isEmpty,
              let host = WindowLayout.parse(layout) else { return false }
        return WindowLayout.panes(host).count > 1
    }
}

/// Who holds a tile's size, for its header and for the touched-last rule: `none` when the host
/// took this phone's size; `host` when it did not and nobody is named, or the holder is this
/// very client; `other` when another client's fit holds the window.
public enum Held: Equatable, Sendable {
    case none, host
    case other(token: String, client: String)

    public static func of(heldSize: Bool, sized: SizedBy?, label: String) -> Held {
        if !heldSize { return .none }
        guard let sized else { return .host }
        if sized.mine && sized.client == label { return .host }
        return .other(token: sized.token, client: sized.client)
    }

    /// The header's word: `held`, or `held by <token> · <client>`.
    public var words: String {
        if case .other(let token, let client) = self { return client.isEmpty ? "held by \(token)" : "held by \(token) · \(client)" }
        return "held"
    }
}

/// The client touched last wins: an interaction with a pane another client holds sends this
/// phone's fit again, two seconds apart at most; nobody's hold, or this phone's own, sends nothing.
public enum Refit {
    public static let gapMs: Int64 = 2_000
    public static func wanted(_ held: Held, lastAt: Int64, now: Int64) -> Bool {
        if case .other = held { return now - lastAt >= gapMs }
        return false
    }
}

/// How a tile draws its pane. A tile the host sized as asked is drawn at the text setting and
/// its rows cut at the tile's columns, which are the pane's. A tile the host did not size as
/// asked is scaled until the pane's columns fit the tile, nothing re-cut. *Reflow* re-cuts the
/// rows at the tile instead of scaling, for a tile this phone does not size. Whatever the tile
/// is drawn at, the fit is measured at the text setting, so a scaled tile never asks the host
/// for the columns it was scaled to.
public enum TileScale {
    public struct Drawn: Equatable, Sendable {
        /// The size the rows are drawn at.
        public var draw: Double
        /// The size the cells a fit asks for are measured at.
        public var cell: Double
        /// Cut the rows at the pane's columns, else the tile's.
        public var paneCols: Bool
    }

    public static func of(fitting: Bool, held: Bool, reflow: Bool, text: Double, fit: Double, zoom: Double) -> Drawn {
        let cell = max(text * zoom, 2)
        if (fitting && !held) || reflow { return Drawn(draw: cell, cell: cell, paneCols: false) }
        return Drawn(draw: max(min(text, fit) * zoom, 2), cell: cell, paneCols: true)
    }
}
