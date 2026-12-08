import Foundation

/// The inbox: every pane that waits for its owner, on every hub, oldest first, then the panes
/// the owner parked for later, oldest parking first, as the hub orders its own. The count in
/// the headers comes from the listings the app already holds; the sheet asks each hub's
/// `/v1/inbox` while it is open and merges what they answer the same way.
public enum Inbox {
    public static func waiting(_ panes: [Pane]) -> [Pane] {
        panes.filter { $0.attention != nil || $0.later }.sorted { a, b in
            if a.later != b.later { return !a.later }
            let ta = a.attention?.at ?? a.laterAt
            let tb = b.attention?.at ?? b.laterAt
            if ta != tb { return ta < tb }
            return a.key < b.key
        }
    }

    /// The row *oldest* opens: the first awake one; nil when every row is parked.
    public static func oldest(_ rows: [Pane]) -> Pane? { rows.first { !$0.later } }

    /// How long ago, in a word or two: `12s`, `3m`, `2h`, `1d`.
    public static func ago(_ at: Int64, now: Int64) -> String {
        let s = max(now &- at, 0)
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86400 { return "\(s / 3600)h" }
        return "\(s / 86400)d"
    }
}
