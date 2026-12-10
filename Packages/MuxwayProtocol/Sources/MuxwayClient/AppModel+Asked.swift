import Foundation
import MuxwayProtocol

// Siri and Shortcuts: the board they are told of, and the one write they may ask for.
extension AppModel {
    /// The board for a voice question. The hubs are listed first when the listing is older than
    /// ten seconds; if every hub answered a moment ago the board is the model's own and `fresh`.
    /// Otherwise (the phone is locked and the token unreadable, or there is no connection) it
    /// is `saved`, the last board the app wrote down, and the answer says its age.
    public func askedBoard(saved: Board) async -> (board: Board, fresh: Bool) {
        guard settings.siriRead else { return (Board.empty, false) }
        // Started while the phone was locked, unlocked since: the tokens can be read now.
        if conns.count < settings.hubs.count { rebuildConns() }
        await listForWatch()
        let oldest = conns.map(\.lastListAt).min() ?? 0
        if !conns.isEmpty, conns.allSatisfy({ $0.listError == nil }), nowMs - oldest <= 15_000 {
            return (Board.parse(boardJson()), true)
        }
        return (saved, false)
    }

    /// Whether Siri and Shortcuts are told anything at all; with this off no pane name leaves the app.
    public var siriReads: Bool { settings.siriRead }

    /// Whether the notice's own text may be said: the owner's setting for notifications decides it here too.
    public var siriText: Bool { settings.notifyText }

    /// Why a voice answer may not even be asked about, or nil: the two switches, then the limit
    /// (one a second, ten a minute). A call that returns nil counted one write.
    public func voiceRefusal() -> String? {
        guard settings.siriRead else { return Asked.off }
        guard settings.siriAnswer else { return Asked.answerOff }
        guard voiceLimit.take(nowMs) else { return Asked.tooFast }
        return nil
    }

    /// A voice answer, after `voiceRefusal` said nil and the owner confirmed aloud. The switches
    /// are looked at again, and the write passes the check every write from outside passes: a
    /// fresh listing, the pane listed and writable, the choice offered. The words for the owner.
    public func answerByVoice(_ key: String, choice: String) async -> String {
        guard settings.siriRead else { return Asked.off }
        guard settings.siriAnswer else { return Asked.answerOff }
        return await answerFromOutside(key, choice: choice)
    }
}
