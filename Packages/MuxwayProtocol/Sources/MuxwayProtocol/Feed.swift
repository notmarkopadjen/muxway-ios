import Foundation

/// The messages sheet's model: every hub's talk feed as one list, the names its rows show, and
/// the mark of the newest entry looked at, per hub, which the count in the headers counts above.
public enum Feed {
    /// Every hub's entries as one list, oldest first.
    public static func merge<C: Collection>(_ perHub: C) -> [TalkEntry] where C.Element == [TalkEntry] {
        perHub.flatMap { $0 }.sorted { a, b in
            if a.at != b.at { return a.at < b.at }
            if a.hub != b.hub { return a.hub < b.hub }
            return a.seq < b.seq
        }
    }

    /// What comes before the first `/`, or all of it without one.
    private static func hostOf(_ address: String) -> Substring {
        address.firstIndex(of: "/").map { address[..<$0] } ?? Substring(address)
    }

    /// A pane's name as its tab shows it, by its current address or, after the address moved, by
    /// its id on the same host; the address without its host when the listing lacks it.
    public static func nameOf(_ panes: [Pane], hub: String, address: String, paneId: String = "") -> String {
        var p = panes.first { $0.hub == hub && $0.address == address }
        if p == nil && !paneId.isEmpty {
            let host = hostOf(address)
            p = panes.first { $0.hub == hub && $0.paneId == paneId && $0.host == host }
        }
        if let p { return p.tab }
        return address.firstIndex(of: "/").map { String(address[address.index(after: $0)...]) } ?? address
    }

    /// How many entries are newer than their hub's mark.
    public static func unseen(_ entries: [TalkEntry], seen: [String: Int64]) -> Int {
        entries.filter { $0.seq > (seen[$0.hub] ?? 0) }.count
    }

    /// The marks moved up to the newest entry of each hub.
    public static func seen(_ entries: [TalkEntry], seen: [String: Int64]) -> [String: Int64] {
        var out = seen
        for e in entries { out[e.hub] = max(out[e.hub] ?? 0, e.seq) }
        return out
    }

    /// The panes a row lays side by side: the two, or the one alone when a client wrote to it.
    public static func panesOf(_ e: TalkEntry) -> [String] {
        guard let from = e.from, from.address != e.to.address else { return [e.to.address] }
        return [from.address, e.to.address]
    }

    /// What a row shows of a text at most.
    public static let maxShown = 200

    /// The row's second line: a mail or typed text as it is, a key or an answer with its kind before it.
    public static func excerpt(_ e: TalkEntry) -> String {
        e.kind == "text" || e.kind == "mail" ? e.text : "\(e.kind): \(e.text)"
    }

    /// The excerpt cut to what a row shows, with an ellipsis where it was cut. The length is
    /// counted as the protocol counts it, in UTF-16 units, and no character is cut in two.
    public static func shown(_ e: TalkEntry) -> String {
        let s = excerpt(e)
        if s.utf16.count <= maxShown { return s }
        var kept = String.UnicodeScalarView()
        var units = 0
        for c in s.unicodeScalars {
            let n = c.value > 0xffff ? 2 : 1
            if units + n > maxShown - 1 { break }
            kept.append(c)
            units += n
        }
        return String(kept) + "…"
    }
}
