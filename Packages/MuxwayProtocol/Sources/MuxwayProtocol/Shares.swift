import Foundation

/// A pane shared read-only by this token: the link, when it ends, how many watch. `password` is
/// in the create answer alone and empty everywhere else; the hub keeps only its hash.
public struct Share: Equatable, Hashable, Sendable {
    public var id: String
    public var url: String
    public var password: String
    public var expires: Int64
    public var host: String
    public var paneId: String
    public var address: String
    public var watching: Int
    public init(id: String, url: String, password: String, expires: Int64, host: String, paneId: String, address: String, watching: Int) {
        self.id = id; self.url = url; self.password = password; self.expires = expires
        self.host = host; self.paneId = paneId; self.address = address; self.watching = watching
    }
}

/// Sharing a pane read-only, the web's helpers: the password the form suggests, the lifetimes
/// offered, which shares are a pane's, and when one ends.
public enum Shares {
    /// A share's id as the hub mints it, the only shape that goes into a path.
    public static let id = Rx("^[A-Za-z0-9_-]{1,64}$")
    public static let minPassword = 8
    public static let maxPassword = 64
    public static let minTtl = 60
    public static let maxTtl = 604800
    public static let maxUrl = 1024

    /// The lifetimes offered, label and seconds.
    public static let lifetimes: [(label: String, seconds: Int)] = [("1 h", 3600), ("24 h", 86400), ("7 d", 604800)]

    private static let alphabet: [Character] = Array("abcdefghijklmnopqrstuvwxyz234567")

    /// Twelve letters and digits from `a-z2-7` in three groups, as the hub would make them: 60 bits.
    public static func suggest() -> String {
        var rnd = SystemRandomNumberGenerator()
        return suggest(&rnd)
    }

    /// The same from a generator of the caller's.
    public static func suggest<G: RandomNumberGenerator>(_ rnd: inout G) -> String {
        var out = ""
        for i in 0..<12 {
            if i > 0 && i % 4 == 0 { out.append("-") }
            out.append(alphabet[Int.random(in: 0..<alphabet.count, using: &rnd)])
        }
        return out
    }

    /// Whether the hub would take the password: 8 to 64 printable characters.
    public static func validPassword(_ p: String) -> Bool {
        (minPassword...maxPassword).contains(p.utf16.count) && Input.printable(p) == p
    }

    /// The live shares of one pane, by host and pane id, so they follow it when it moves.
    public static func of(_ shares: [Share], pane: Pane) -> [Share] { shares.filter { $0.host == pane.host && $0.paneId == pane.paneId } }

    /// When a share ends, in the device's zone: `Nov 5, 10:12`.
    public static func until(_ expires: Int64, zone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = zone
        f.dateFormat = "MMM d, HH:mm"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(expires)))
    }
}
