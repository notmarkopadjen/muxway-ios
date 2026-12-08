import Foundation

/// The rows of the `+` menu after the tabs, from the listing the client holds: one more pane
/// beside the focused one, a session on its host, the minimised panes, then every other
/// readable pane not on screen, by hub (with several), host and session in listing order.
public enum AddMenu {
    public static let maxTiles = 4

    public enum Row: Equatable, Hashable, Sendable {
        /// `+ pane`, beside `pane`; `reason` says why it is off.
        case newPane(pane: Pane, reason: String? = nil)
        /// `+ session` on the focused pane's host.
        case newSession(hub: String, host: String, reason: String? = nil)
        case rule
        case heading(text: String)
        /// An existing pane; `minimised` when it is in the row above the keys.
        case item(pane: Pane, minimised: Bool)
    }

    /// The rows by what `key` says of each, the groups in the order their first row came.
    private static func grouped(_ rows: [Pane], _ key: (Pane) -> String) -> [(key: String, rows: [Pane])] {
        var out: [(key: String, rows: [Pane])] = []
        var at: [String: Int] = [:]
        for r in rows {
            let k = key(r)
            if let i = at[k] { out[i].rows.append(r) } else { at[k] = out.count; out.append((k, [r])) }
        }
        return out
    }

    /// `open` are the tiles on screen, `minimised` the parked panes in the row below, `focused` the
    /// focused tile's key; `hubName` names a hub for its heading, drawn only with several hubs.
    public static func rows(_ panes: [Pane], hosts: [Host], open: [String], minimised: [String], focused: String,
                            hubName: (String) -> String = { $0 }) -> [Row] {
        var out: [Row] = []
        let pane = panes.first { $0.key == focused }
        if let pane {
            let host = hosts.first { $0.hub == pane.hub && $0.name == pane.host }
            out.append(.newPane(pane: pane, reason: !pane.writable ? "read only" : nil))
            out.append(.newSession(hub: pane.hub, host: pane.host, reason: host?.sessions != true ? "no sessions here" : nil))
        }
        if open.count >= maxTiles { out.append(.heading(text: "four open: a pick replaces \(pane?.tab ?? "the focused pane")")) }
        let below = minimised.compactMap { k in panes.first { $0.key == k } }
        if !below.isEmpty {
            out.append(.rule)
            for p in below { out.append(.item(pane: p, minimised: true)) }
        }
        let rest = panes.filter { !open.contains($0.key) && !minimised.contains($0.key) && $0.key != focused }
        if !rest.isEmpty {
            out.append(.rule)
            let hubs = grouped(rest) { $0.hub }
            for (hub, inHub) in hubs {
                for (host, inHost) in grouped(inHub, { $0.host }) {
                    for (session, inSession) in grouped(inHost, { $0.session }) {
                        out.append(.heading(text: hubs.count > 1 ? "\(hubName(hub)) · \(host) · \(session)" : "\(host) · \(session)"))
                        for p in inSession { out.append(.item(pane: p, minimised: false)) }
                    }
                }
            }
        }
        return out
    }
}
