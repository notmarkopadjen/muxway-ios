import Foundation

/// A tile shows its own pane or nothing. An address is a position (`work/1.1`), and the host
/// renumbers panes when one of their window closes, so a tile knows its pane by the host's id,
/// takes no read that names another pane at its address, follows its pane to its new address
/// when a listing shows it there, and closes when its host is listed without it.
public enum Follow {
    /// A pane's id as tmux writes it, bounded as every field of a listing is: 16 characters at most.
    public static let id = Rx("^%[0-9]{1,15}$")

    /// An id as the hub listed it: the grammar's, or empty, which is no id.
    public static func id(_ raw: String) -> String { id.matches(raw) ? raw : "" }

    /// Whether a read at the tile's address is the tile's pane: the same id, or none learnt yet.
    public static func own(_ tile: String, read: String) -> Bool { tile.isEmpty || tile == read }

    /// What one listing says about the open tiles: the keys that moved, old to new, and the keys whose pane is gone.
    public struct Outcome: Equatable, Hashable, Sendable {
        public var moved: [String: String]
        public var gone: [String]
        public init(moved: [String: String], gone: [String]) { self.moved = moved; self.gone = gone }
        public var empty: Bool { moved.isEmpty && gone.isEmpty }
    }

    /// One pass over `hub`'s listing for the keys the app remembers something by, `open`: the
    /// view's tiles, and the panes that are no tile now. `idOf` is a key's pane id ("" for none),
    /// `missing` the keys whose read found no pane at the address, `panes` the hub's listing with
    /// the hub set on every pane, `hostOnline` what the hosts listing says. A tile without an id is
    /// left to its reads, unless they found nothing. A tile whose pane is listed elsewhere moves; one
    /// whose pane is in no listing is gone when its host is there without it (online, or any pane
    /// of it listed, or the read found nothing), and kept while the host itself is away.
    public static func reconcile(_ hub: String, open: [String], idOf: (String) -> String, missing: Set<String>, panes: [Pane],
                                 hostOnline: (String) -> Bool) -> Outcome {
        var moved: [String: String] = [:]
        var gone: [String] = []
        let mine = panes.filter { $0.hub == hub }
        for k in open {
            if Keys.hub(k) != hub { continue }
            let address = Keys.address(k)
            let host = address.firstIndex(of: "/").map { String(address[..<$0]) } ?? address
            let id = idOf(k)
            if id.isEmpty {
                if missing.contains(k) { gone.append(k) }
                continue
            }
            if let now = mine.first(where: { $0.host == host && $0.paneId == id }) {
                if now.key != k { moved[k] = now.key }
                continue
            }
            if hostOnline(host) || mine.contains(where: { $0.host == host }) || missing.contains(k) { gone.append(k) }
        }
        return Outcome(moved: moved, gone: gone)
    }
}
