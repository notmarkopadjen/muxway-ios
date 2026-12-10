import Foundation
import MuxwayProtocol

/// Where a hub's token lives. On Apple's platforms the one implementation is the Keychain
/// (`Vault` in MuxwayShared); tests keep tokens in memory.
public protocol TokenStore: AnyObject {
    func token(hub: String) -> String?
    func save(hub: String, token: String) throws
    func delete(hub: String)
    func has(hub: String) -> Bool
}

/// Plain preferences: everything but the token.
public protocol KeyValueStore: AnyObject {
    func string(_ key: String) -> String?
    func set(_ key: String, _ value: String?)
}

public final class MemoryTokens: TokenStore {
    private var tokens: [String: String] = [:]
    public init(_ tokens: [String: String] = [:]) { self.tokens = tokens }
    public func token(hub: String) -> String? { tokens[hub] }
    public func save(hub: String, token: String) throws { tokens[hub] = token }
    public func delete(hub: String) { tokens[hub] = nil }
    public func has(hub: String) -> Bool { tokens[hub] != nil }
}

public final class MemoryStore: KeyValueStore {
    public private(set) var values: [String: String] = [:]
    public init(_ values: [String: String] = [:]) { self.values = values }
    public func string(_ key: String) -> String? { values[key] }
    public func set(_ key: String, _ value: String?) { values[key] = value }
}

/// Everything the owner sets, as the Android client keeps it, less what iOS has no use for
/// (the hardware keyboard switch) and with the cover in place of the screenshot block.
public struct Settings: Equatable, Sendable {
    public var hubs: [Hub] = []
    public var refreshSeconds = 2
    public var lines = 200
    /// The pane text's size in points at the system's default text size.
    public var textSize = 12
    public var theme = "amber"
    /// Cover the app in the switcher and hide panes while the screen is recorded or mirrored.
    public var cover = false
    public var effects = true
    public var reflow = false
    /// Tell about waiting panes with notifications, while the app is open or was a moment ago.
    public var notify = true
    public var notifyText = false
    public var watchAnswer = false
    /// A text the watch sends to a Claude Code pane asks for a brief answer, on a host that takes the word.
    public var watchBrief = true
    /// Siri and Shortcuts are told the panes' names, states and questions. Off: they are told nothing.
    public var siriRead = false
    /// Siri may answer a question with one of its choices, after asking aloud. Needs `siriRead`.
    public var siriAnswer = false
    /// The names of a shell pane's directory on its screen are links.
    public var names = true
    /// The ghost word after what is typed into a shell pane.
    public var suggest = true

    public init() {}

    public static let themes = ThemeTokens.all.map(\.name)
}

/// Loads and saves `Settings`, the sent lines and the talk marks through a `KeyValueStore`.
public final class SettingsStore {
    private let store: KeyValueStore
    private let debug: Bool

    /// `debug`: a debug build, which may keep a hub on this device's loopback in the clear.
    public init(_ store: KeyValueStore, debug: Bool) { self.store = store; self.debug = debug }

    private func int(_ key: String, _ fallback: Int, _ range: ClosedRange<Int>) -> Int {
        guard let v = store.string(key).flatMap({ Int($0) }) else { return fallback }
        return min(max(v, range.lowerBound), range.upperBound)
    }

    private func bool(_ key: String, _ fallback: Bool) -> Bool {
        switch store.string(key) {
        case "1": return true
        case "0": return false
        default: return fallback
        }
    }

    public func load() -> Settings {
        let d = Settings()
        var s = Settings()
        s.hubs = Hubs.decode(store.string("hubs"), debug: debug)
        s.refreshSeconds = int("refresh", d.refreshSeconds, 1...60)
        s.lines = int("lines", d.lines, 10...2000)
        s.textSize = int("text_size", d.textSize, 6...24)
        let theme = store.string("theme") ?? d.theme
        s.theme = Settings.themes.contains(theme) ? theme : d.theme
        s.cover = bool("cover", d.cover)
        s.effects = bool("effects", d.effects)
        s.reflow = bool("reflow", d.reflow)
        s.notify = bool("notify", d.notify)
        s.notifyText = bool("notify_text", d.notifyText)
        s.watchAnswer = bool("watch_answer", d.watchAnswer)
        s.watchBrief = bool("watch_brief", d.watchBrief)
        s.siriRead = bool("siri_read", d.siriRead)
        s.siriAnswer = s.siriRead && bool("siri_answer", d.siriAnswer)
        s.names = bool("names", d.names)
        s.suggest = bool("suggest", d.suggest)
        return s
    }

    public func save(_ s: Settings) {
        store.set("hubs", Hubs.encode(s.hubs))
        store.set("refresh", String(s.refreshSeconds))
        store.set("lines", String(s.lines))
        store.set("text_size", String(s.textSize))
        store.set("theme", s.theme)
        for (key, value) in [("cover", s.cover), ("effects", s.effects), ("reflow", s.reflow), ("notify", s.notify),
                             ("notify_text", s.notifyText), ("watch_answer", s.watchAnswer), ("watch_brief", s.watchBrief),
                             ("names", s.names), ("suggest", s.suggest), ("siri_read", s.siriRead),
                             ("siri_answer", s.siriRead && s.siriAnswer)] {
            store.set(key, value ? "1" : "0")
        }
    }

    /// The last lines sent to a shell, newest first, for the command row.
    public func recent() -> [String] { (store.string("recent") ?? "").split(separator: "\n").map(String.init) }
    public func saveRecent(_ lines: [String]) { store.set("recent", lines.joined(separator: "\n")) }

    /// The newest talk entry looked at, per hub id, so the messages count survives a restart.
    public func talkSeen() -> [String: Int64] {
        var out: [String: Int64] = [:]
        for line in (store.string("talk_seen") ?? "").split(separator: "\n") {
            guard let i = line.firstIndex(of: "=") else { continue }
            out[String(line[..<i])] = Int64(line[line.index(after: i)...]) ?? 0
        }
        return out
    }

    public func saveTalkSeen(_ seen: [String: Int64]) {
        store.set("talk_seen", seen.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "\n"))
    }
}
