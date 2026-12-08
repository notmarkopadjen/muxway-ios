import Foundation

/// A pane's key on the phone: `<hub id>:<address>`, the hub being the app's own id for it.
/// The address alone is the key of the first hub, so links and watch rows from before the
/// hub part still open something. Keys never reach a hub; the address does.
public enum Keys {
    private static let hubId = Rx("^[a-z0-9]{1,16}$")

    public static func make(_ hub: String, _ address: String) -> String { hub.isEmpty ? address : "\(hub):\(address)" }

    /// The hub part, or "" for a bare address.
    public static func hub(_ key: String) -> String {
        guard let i = key.firstIndex(of: ":") else { return "" }
        return String(key[..<i])
    }

    public static func address(_ key: String) -> String {
        guard let i = key.firstIndex(of: ":") else { return key }
        return String(key[key.index(after: i)...])
    }

    public static func valid(_ key: String) -> Bool {
        let h = hub(key)
        return (h.isEmpty || hubId.matches(h)) && Address.valid(address(key))
    }
}

/// A pane's address as the protocol writes it: `host/session/window.pane`, or `host/@alias`.
public enum Address {
    private static let full = Rx("^[a-z0-9-]{1,32}/[A-Za-z0-9._-]{1,64}/([A-Za-z0-9._-]{1,64}|[0-9]{1,4})\\.[0-9]{1,4}$")
    private static let alias = Rx("^[a-z0-9-]{1,32}/@[a-z0-9-]{1,32}$")

    public static func valid(_ s: String) -> Bool { s.utf16.count <= 200 && (full.matches(s) || alias.matches(s)) }
}
