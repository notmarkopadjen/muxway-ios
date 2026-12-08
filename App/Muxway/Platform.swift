import Foundation
import MuxwayClient
import MuxwayProtocol
import MuxwayShared
import UIKit

/// The Keychain as the model's token store.
final class KeychainTokens: TokenStore {
    func token(hub: String) -> String? { Vault.token(hub: hub) }
    func save(hub: String, token: String) throws { try Vault.save(hub: hub, token: token) }
    func delete(hub: String) { Vault.delete(hub: hub) }
    func has(hub: String) -> Bool { Vault.has(hub: hub) }
}

/// The app's own preferences: everything but the token.
final class DefaultsStore: KeyValueStore {
    private let defaults: UserDefaults
    init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }
    func string(_ key: String) -> String? { defaults.string(forKey: "muxway." + key) }
    func set(_ key: String, _ value: String?) {
        if let value { defaults.set(value, forKey: "muxway." + key) } else { defaults.removeObject(forKey: "muxway." + key) }
    }
}

enum Build {
    #if DEBUG
    static let debug = true
    #else
    static let debug = false
    #endif

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// The device as the system names its kind ("iPhone"): the label other clients show for a fit.
    @MainActor static var model: String { UIDevice.current.model }

    @MainActor static var userAgent: String { "muxway-ios/\(version)" }
}

/// What a test or a screenshot run asks of the app through launch arguments. Read only in a
/// debug build; a release build has no fixture and no way to be handed a hub from outside.
struct Launch {
    /// `-fixture demo`: no network at all, the synthetic hub of `FixtureHub`.
    var fixture: String?
    /// `-screen list|pane|tiles|inbox|mail|settings|hubs`: where the app opens.
    var screen: String?
    /// `-theme amber|green|paper`.
    var theme: String?
    /// `-uitestHub <url> -uitestToken <token>`: a throwaway hub, kept in memory, never in the Keychain.
    var hub: String?
    var token: String?
    /// `-uitestReset YES`: forget the hubs and their tokens before starting (the real stores).
    var reset = false

    static func read() -> Launch {
        guard Build.debug else { return Launch() }
        let d = UserDefaults.standard
        return Launch(fixture: d.string(forKey: "fixture"), screen: d.string(forKey: "screen"), theme: d.string(forKey: "theme"),
                      hub: d.string(forKey: "uitestHub"), token: d.string(forKey: "uitestToken"), reset: d.bool(forKey: "uitestReset"))
    }
}
