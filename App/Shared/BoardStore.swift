import Foundation
import MuxwayProtocol

/// The last board, kept where an app and its widgets both read it: the app group's preferences.
/// On the watch it is the board the phone sent; on the iPhone the one the app ranked after its
/// last listing. It holds pane names and states, never a token: a widget has none, and the
/// watch has none.
enum BoardStore {
    private static var group: String { Bundle.main.object(forInfoDictionaryKey: "MuxwayAppGroup") as? String ?? "" }
    private static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    static func save(_ json: String, theme: String?) {
        defaults.set(json, forKey: "board")
        defaults.set(true, forKey: "connected")
        if let theme { defaults.set(theme, forKey: "theme") }
    }

    /// The phone holds no hub any more: nothing of the panes it listed stays behind.
    static func clear(theme: String?) {
        defaults.removeObject(forKey: "board")
        defaults.set(false, forKey: "connected")
        if let theme { defaults.set(theme, forKey: "theme") }
    }

    static func load() -> Board { Board.parse(defaults.string(forKey: "board")) }

    /// False only after `clear`: the watch never clears, and a phone that never saved has no board yet.
    static var connected: Bool { defaults.object(forKey: "connected") as? Bool ?? true }

    static var theme: ThemeTokens { ThemeTokens.named(defaults.string(forKey: "theme") ?? "amber") }

    /// What is wrong with the board, in the words every surface uses; nil when it is current.
    static func problem(_ board: Board, now: Int64) -> String? { Glance.problem(board, now: now, connected: connected) }

    static func rgb(_ value: UInt32) -> (Double, Double, Double) {
        (Double((value >> 16) & 0xff) / 255, Double((value >> 8) & 0xff) / 255, Double(value & 0xff) / 255)
    }
}
