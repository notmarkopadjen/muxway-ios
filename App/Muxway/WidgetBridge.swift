import AppIntents
import Foundation
import MuxwayClient
import MuxwayProtocol
import WidgetKit

/// The phone's own glanceable surfaces. After every listing the board is saved where the
/// widget extension reads it (the app group's preferences: pane names and states, never a
/// token), and the widgets are asked to draw again when what they show has changed. With no hub
/// left the board is cleared, so nothing of a removed hub's panes stays on a Lock Screen.
@MainActor
final class WidgetBridge {
    private let model: AppModel
    private var shown = ""
    private var reloadedAt: Int64 = 0
    private var names = ""

    init(model: AppModel) { self.model = model }

    func listed() {
        let now = Int64(Date().timeIntervalSince1970)
        let theme = model.settings.theme
        let stamp: String
        if model.hasToken {
            let json = model.boardJson()
            BoardStore.save(json, theme: theme)
            // The board carries its own time: only what the rows say is compared.
            stamp = Board(rows: Board.parse(json).rows, at: 0, live: true).json() + theme
        } else {
            BoardStore.clear(theme: theme)
            stamp = "none " + theme
        }
        // A timeline ends in *stale* ten minutes after its board: one that says the same for
        // long is drawn again well before that, so a board the app keeps current never reads stale.
        if stamp != shown || now - reloadedAt > 240 {
            shown = stamp
            reloadedAt = now
            WidgetCenter.shared.reloadAllTimelines()
        }
        siri()
    }

    /// The phrases that name a pane ("how is deploy") are built from the panes Siri may know:
    /// the system is told again when that list changes, and told an empty one when Siri is off.
    func siri() {
        let now = model.siriReads ? Board.parse(model.boardJson()).rows.map(\.name).joined(separator: "\n") : ""
        guard now != names else { return }
        names = now
        MuxwayShortcuts.updateAppShortcutParameters()
    }
}
