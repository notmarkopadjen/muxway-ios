import Foundation
import MuxwayProtocol

/// One notification: a pane that waits for its owner. Nothing of a token is ever in one, and
/// the pane's own text only with the *notification text* setting.
public struct Notice: Equatable, Hashable, Sendable {
    /// The pane's key: the notification's identifier, so one pane has one notification.
    public var key: String
    public var kind: String
    public var title: String
    public var body: String
    /// A question's fixed answers, as actions after *Open*.
    public var choices: [String]
    /// When the pane began to wait: a pane that waits again later is told again.
    public var at: Int64

    /// What tells two states of one pane's notification apart.
    public var stamp: String { "\(kind) \(at) \(choices.joined(separator: "|"))" }
}

public enum Notices {
    /// The category a notification is filed under: `muxway.wait` without answers, and one
    /// category per set of choices, since iOS fixes a category's actions when it is registered.
    public static let plain = "muxway.wait"
    public static let open = "muxway.open"
    public static let choicePrefix = "muxway.choice."

    public static func category(_ choices: [String]) -> String {
        choices.isEmpty ? plain : "muxway.ask." + choices.map { String($0.utf8.count) + ":" + $0 }.joined()
    }

    /// One notice per pane that waits and is not parked, oldest first.
    public static func of(_ panes: [Pane], withText: Bool) -> [Notice] {
        Inbox.waiting(panes).filter { !$0.later }.compactMap { p in
            guard let a = p.attention else { return nil }
            let glyph = Lens.glyph(.waiting, a.kind) ?? "!"
            let title = "\(glyph) \(a.kind) · \(p.tab)"
            let body = withText && !a.text.isEmpty ? a.text : p.place
            // Answers only where a request could follow: a writable pane with a real question.
            let choices = p.writable && a.kind == "question" ? Input.choices(a.choices) : []
            return Notice(key: p.key, kind: a.kind, title: title, body: body, choices: choices, at: a.at)
        }
    }

    /// What to post and what to take away, given what is shown (`key` to `stamp`).
    public static func plan(shown: [String: String], now: [Notice]) -> (post: [Notice], remove: [String]) {
        let post = now.filter { shown[$0.key] != $0.stamp }
        let keys = Set(now.map(\.key))
        return (post, shown.keys.filter { !keys.contains($0) }.sorted())
    }
}
