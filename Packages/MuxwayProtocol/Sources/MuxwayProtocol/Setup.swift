import Foundation

/// The connect code: `muxway://connect?hub=<url>&token=<token>`, as `scripts/connect-qr.py`
/// prints it. Parsing only; the URL and token still go through the same checks as typed ones.
public enum Setup {
    public static let prefix = "muxway://connect?"
    private static let max = 1024

    public struct Code: Equatable, Hashable, Sendable {
        public var hub: String
        public var token: String
        public init(hub: String, token: String) { self.hub = hub; self.token = token }
    }

    /// Nil unless this is a connect code with a hub and a printable token.
    public static func parse(_ text: String) -> Code? {
        if text.utf16.count > max || !JavaText.starts(text, prefix) { return nil }
        var hub: String?
        var token: String?
        for part in text.unicodeScalars.dropFirst(prefix.unicodeScalars.count).split(separator: "&", omittingEmptySubsequences: false) {
            guard let eq = part.firstIndex(of: "="), eq > part.startIndex else { continue }
            guard let value = decode(String(part[part.index(after: eq)...])) else { return nil }
            switch String(part[..<eq]) {
            case "hub": hub = value
            case "token": token = value
            default: break
            }
        }
        guard let hub, let token, !hub.isEmpty, !token.isEmpty else { return nil }
        if Input.printable(token) != token || Input.printable(hub) != hub { return nil }
        return Code(hub: hub, token: token)
    }

    private static func hex(_ c: UInt8) -> UInt8? {
        switch c {
        case 0x30...0x39: return c - 0x30
        case 0x41...0x46: return c - 0x41 + 10
        case 0x61...0x66: return c - 0x61 + 10
        default: return nil
        }
    }

    /// Percent-decoding into UTF-8; a broken escape or invalid byte sequence is nil.
    private static func decode(_ text: String) -> String? {
        let s = Array(text.utf8)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(s.count)
        var i = 0
        while i < s.count {
            let c = s[i]
            if c == 0x25 {
                if i + 2 >= s.count { return nil }
                guard let hi = hex(s[i + 1]), let lo = hex(s[i + 2]) else { return nil }
                bytes.append(hi * 16 + lo)
                i += 3
            } else {
                if c > 0x7f { return nil }
                bytes.append(c)
                i += 1
            }
        }
        // Decoding mends what is not UTF-8; what it had to mend no longer says the same bytes.
        let out = String(decoding: bytes, as: UTF8.self)
        return Array(out.utf8) == bytes ? out : nil
    }
}
