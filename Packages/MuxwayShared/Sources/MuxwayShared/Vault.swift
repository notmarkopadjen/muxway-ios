import Foundation
import Security

/// A hub's token, in the Keychain and nowhere else: one generic password per hub id, readable
/// while the device is unlocked, on this device only, never synchronised. Nothing here logs,
/// and no error carries the token.
public enum Vault {
    /// The Keychain service every token item is filed under.
    public static let service = "muxway.hub.token"

    public enum VaultError: Error, Equatable { case keychain(OSStatus) }

    private static func query(_ hub: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: hub,
            // Only items that never sync are looked at, so a synced item of the same name is not ours.
            kSecAttrSynchronizable as String: false,
        ]
    }

    /// Stores the token for a hub, replacing the one it had.
    public static func save(hub: String, token: String) throws {
        delete(hub: hub)
        var item = query(hub)
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw VaultError.keychain(status) }
    }

    /// The hub's token, or nil when there is none or the Keychain is locked.
    public static func token(hub: String) -> String? {
        var q = query(hub)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func has(hub: String) -> Bool {
        var q = query(hub)
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    public static func delete(hub: String) {
        SecItemDelete(query(hub) as CFDictionary)
    }

    /// What the Keychain says of the item, without its data: for the test that checks the item
    /// is this device's only and does not sync (s15).
    public struct Attributes: Equatable, Sendable {
        public let accessible: String
        public let synchronizable: Bool
        public var thisDeviceOnly: Bool { accessible == (kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String) }
    }

    public static func attributes(hub: String) -> Attributes? {
        var q = query(hub)
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let attrs = out as? [String: Any] else { return nil }
        let accessible = attrs[kSecAttrAccessible as String] as? String ?? ""
        let sync = (attrs[kSecAttrSynchronizable as String] as? NSNumber)?.boolValue ?? false
        return Attributes(accessible: accessible, synchronizable: sync)
    }
}
