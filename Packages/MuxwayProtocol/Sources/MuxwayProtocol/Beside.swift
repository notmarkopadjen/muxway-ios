import Foundation

/// Laying the pane a tile talks with beside it, the browser's rule: swapped next to the tile
/// when open, opened after it when there is room, in the place of the tile focused longest ago
/// (never the tile itself) when the view is full.
public enum Beside {
    public static let maxTiles = 4

    /// `open` with `partner` next to `at`; `focusedAt` says when each open pane was last focused.
    public static func lay(_ open: [String], at: String, partner: String, focusedAt: [String: Int64], max: Int = maxTiles) -> [String] {
        guard let i = open.firstIndex(of: at), partner != at else { return open }
        let slot = i + 1 < open.count ? i + 1 : i - 1
        if let j = open.firstIndex(of: partner) {
            if abs(j - i) == 1 || !open.indices.contains(slot) { return open }
            var out = open
            out[j] = open[slot]
            out[slot] = partner
            return out
        }
        if open.count < max { return Array(open.prefix(i + 1)) + [partner] + Array(open.dropFirst(i + 1)) }
        // A view of the one tile has no place to give.
        if !open.indices.contains(slot) { return open }
        // The neighbour's slot gives way unless another tile was focused longer ago.
        var victim = slot
        var oldest = focusedAt[open[slot]] ?? 0
        for (k, x) in open.enumerated() {
            let t = focusedAt[x] ?? 0
            if k != i && t < oldest { oldest = t; victim = k }
        }
        var out = open
        out[victim] = partner
        return out
    }

    /// The panes `pane` talked with that the listing has, each once, in the order the listing names them.
    public static func partners(_ pane: Pane, panes: [Pane]) -> [Pane] {
        var seen = Set<String>()
        var out: [Pane] = []
        for t in pane.talk {
            let key = Keys.make(pane.hub, t.address)
            guard let p = panes.first(where: { $0.key == key }), seen.insert(p.key).inserted else { continue }
            out.append(p)
        }
        return out
    }
}
