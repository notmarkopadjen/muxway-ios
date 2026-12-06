import Foundation

/// One hub the app knows: its token sits in the Keychain under the id.
public struct Hub: Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var url: String
    public init(id: String, name: String, url: String) { self.id = id; self.name = name; self.url = url }
}

/// The hubs list as it is kept in preferences, and the rules an entry follows.
public enum Hubs {
    public static let max = 32
    public static let name = Rx("[a-z0-9-]{1,32}")
    private static let id = Rx("[a-z0-9]{1,16}")
    private static let other = Rx("[^a-z0-9-]")

    public static func encode(_ hubs: [Hub]) -> String {
        let arr = hubs.map { ["id": $0.id, "name": $0.name, "url": $0.url] }
        guard let data = try? JSONSerialization.data(withJSONObject: arr, options: [.sortedKeys]) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Whatever is well shaped, one per id and per URL, in the order kept. `debug` is passed on to `HubUrl`.
    public static func decode(_ json: String?, debug: Bool = false) -> [Hub] {
        guard let json, !json.isEmpty, let arr = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [Any] else { return [] }
        var out: [Hub] = []
        for item in arr {
            guard let o = item as? [String: Any], let hubId = o["id"] as? String, let hubName = o["name"] as? String,
                  let url = HubUrl.check(o["url"] as? String ?? "", debug: debug).url else { continue }
            if !id.matches(hubId) || !name.matches(hubName) { continue }
            if out.contains(where: { $0.id == hubId || $0.url == url }) { continue }
            if out.count < max { out.append(Hub(id: hubId, name: hubName, url: url)) }
        }
        return out
    }

    /// A fresh id: eight of a-z and 0-9, from the system's random source.
    public static func newId(_ taken: [Hub]) -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        var rng = SystemRandomNumberGenerator()
        while true {
            let candidate = String((0..<8).map { _ in alphabet[Int(rng.next(upperBound: UInt32(alphabet.count)))] })
            if !taken.contains(where: { $0.id == candidate }) { return candidate }
        }
    }

    /// A name from the host when the person gives none: `hub.example.com` → `hub-example-com`.
    public static func defaultName(_ url: String, taken: [Hub]) -> String {
        var host = Substring(url)
        if let r = host.range(of: "://") { host = host[r.upperBound...] }
        if let i = host.firstIndex(of: "/") { host = host[..<i] }
        if let i = host.firstIndex(of: ":") { host = host[..<i] }
        var base = other.replace(host.lowercased(), with: "-").trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        base = String(base.prefix(32))
        if base.isEmpty { base = "hub" }
        if !taken.contains(where: { $0.name == base }) { return base }
        var n = 2
        while true {
            let candidate = String(base.prefix(32 - String(n).count - 1)) + "-\(n)"
            if !taken.contains(where: { $0.name == candidate }) { return candidate }
            n += 1
        }
    }
}
