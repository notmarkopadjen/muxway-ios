import Foundation
import MuxwayProtocol

/// The last board the phone sent, kept where the watch app and its widgets both read it: the
/// app group's preferences. It holds pane names and states, never a token: the watch has none.
enum BoardStore {
    private static var group: String { Bundle.main.object(forInfoDictionaryKey: "MuxwayAppGroup") as? String ?? "" }
    private static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    static func save(_ json: String, theme: String?) {
        defaults.set(json, forKey: "board")
        if let theme { defaults.set(theme, forKey: "theme") }
    }

    static func load() -> Board { Board.parse(defaults.string(forKey: "board")) }

    static var theme: ThemeTokens { ThemeTokens.named(defaults.string(forKey: "theme") ?? "amber") }

    /// What is wrong with the board, in the words every surface of the watch uses; nil when it is current.
    static func problem(_ board: Board, now: Int64) -> String? {
        if board.at == 0 { return "no board yet" }
        if !board.live { return "paused" }
        if board.stale(now) { return "stale" }
        return nil
    }

    static func rgb(_ value: UInt32) -> (Double, Double, Double) {
        (Double((value >> 16) & 0xff) / 255, Double((value >> 8) & 0xff) / 255, Double(value & 0xff) / 255)
    }
}
