import Foundation

/// One row of a pane's mail sheet: what came in (`out` false) or what the pane sent. `who` is the
/// other pane, or nil for a client that is not a pane (the owner's own mail, shown as *you*);
/// `cut` says the text is the feed's excerpt, since the token does not read the recipient's
/// mailbox; `unread` is nil when nobody knows (an excerpt); `yours` marks the owner's mail to a
/// partner, from the feed.
public struct MailRow: Equatable, Hashable, Sendable {
    public var key: String
    public var out: Bool
    public var who: End?
    public var at: Int64
    public var actor: String
    public var text: String
    public var cut: Bool
    public var id: Int64
    public var replyTo: Int64
    public var unread: Bool?
    public var replied: Bool
    public var yours: Bool

    public init(key: String, out: Bool, who: End?, at: Int64, actor: String, text: String, cut: Bool = false, id: Int64 = 0,
                replyTo: Int64 = 0, unread: Bool? = nil, replied: Bool = false, yours: Bool = false) {
        self.key = key; self.out = out; self.who = who; self.at = at; self.actor = actor; self.text = text
        self.cut = cut; self.id = id; self.replyTo = replyTo; self.unread = unread; self.replied = replied; self.yours = yours
    }
}

/// The rows of a pane's mail sheet, as the web's mail window builds them: the pane's mailbox,
/// what it sent (from the feed, the whole text where the token reads the recipient's mailbox,
/// else the excerpt marked cut), and the owner's own mail to the panes of that conversation,
/// merged by time. Everything is one hub's: the feed entries carry the hub, the boxes are by address.
public enum MailRows {
    /// What a mail may hold, the feed's excerpt, and how many of either are kept.
    public static let maxText = 4000
    public static let maxExcerpt = 200
    public static let maxLetters = 200
    public static let maxEntries = 100

    public static func rows(_ me: Pane, box: [Letter], feed: [TalkEntry], partnerBoxes: [String: [Letter]]) -> [MailRow] {
        var rows: [MailRow] = []
        for m in box {
            rows.append(MailRow(key: "in\(m.id)", out: false, who: m.from, at: m.at, actor: m.actor, text: m.text,
                                id: m.id, replyTo: m.replyTo, unread: m.unread, replied: m.replied))
        }
        func sent(_ e: TalkEntry, yours: Bool = false) -> MailRow {
            let whole = partnerBoxes[e.to.address]?.first { $0.id == e.id }
            return MailRow(
                key: "out\(e.hub):\(e.seq)", out: true, who: e.to, at: e.at, actor: e.actor, text: whole?.text ?? e.text,
                cut: whole == nil && e.bytes > e.text.utf16.count, id: e.id, replyTo: e.replyTo,
                unread: whole?.unread, replied: whole?.replied == true, yours: yours
            )
        }
        for e in feed where e.hub == me.hub && e.kind == "mail" {
            if let from = e.from, isSelf(me, from), !isSelf(me, e.to) { rows.append(sent(e)) }
        }
        // The owner's mail to the panes of this conversation, the sheet being where it was written.
        let partners = Set(rows.compactMap { $0.who?.address })
        for e in feed where e.hub == me.hub && e.kind == "mail" && e.from == nil && partners.contains(e.to.address) {
            rows.append(sent(e, yours: true))
        }
        return JavaText.sorted(rows) { ($0.at, $0.id) < ($1.at, $1.id) }
    }

    private static func isSelf(_ me: Pane, _ end: End) -> Bool { end.host == me.host && end.paneId == me.paneId }

    /// The panes of the conversation the token reads, whose mailboxes give the whole texts of what
    /// went to them: the senders and the recipients that are in the listing, without the pane itself.
    public static func sentTo(_ me: Pane, box: [Letter], feed: [TalkEntry], listed: [Pane]) -> [String] {
        var out = Set<String>()
        for m in box { if let from = m.from { out.insert(from.address) } }
        for e in feed where e.hub == me.hub && e.kind == "mail" {
            if let from = e.from, isSelf(me, from) { out.insert(e.to.address) }
        }
        out.remove(me.address)
        return out.filter { a in listed.contains { $0.hub == me.hub && $0.address == a } }.sorted(by: JavaText.less)
    }

    /// The panes the rows name, newest first, without the pane itself: the line's targets after it.
    public static func partners(_ rows: [MailRow], self me: String) -> [String] {
        var seen: [String] = []
        var have = Set<String>()
        for r in rows.reversed() {
            if let who = r.who, who.address != me, have.insert(who.address).inserted { seen.append(who.address) }
        }
        return seen
    }
}
