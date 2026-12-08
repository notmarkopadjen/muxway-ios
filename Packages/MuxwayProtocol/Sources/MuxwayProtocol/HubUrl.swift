import Foundation

/// The hub's base URL as the user typed it, checked and normalised.
public enum HubUrl {
    /// The hosts a debug build may reach in the clear: this device, where a test hub listens.
    private static let loopback: Set<String> = ["localhost", "127.0.0.1", "[::1]"]

    private struct Parts {
        var scheme: String
        var host: String
        var user: Bool
        var port: Int?
        var path: String
        var query: Bool
    }

    /// Returns the normalised URL or nil with a reason. `debug` admits plain HTTP to this device
    /// itself (`localhost`, `127.0.0.1`, `[::1]`); without it every hub is HTTPS.
    public static func check(_ raw: String, debug: Bool = false) -> (url: String?, why: String?) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return (nil, "Hub URL is empty") }
        if !s.contains("://") { s = "https://\(s)" }
        guard let u = parse(s) else { return (nil, "Not a URL") }
        if u.user { return (nil, "No user name in the URL") }
        if u.query { return (nil, "No query in the URL") }
        let scheme = u.scheme.lowercased()
        switch scheme {
        case "https": break
        case "http":
            if !(debug && loopback.contains(u.host.lowercased())) { return (nil, "Plain HTTP only to localhost") }
        default: return (nil, "Only https")
        }
        let port = u.port.map { $0 > 0 ? ":\($0)" : "" } ?? ""
        var path = Substring(u.path)
        while path.hasSuffix("/") { path = path.dropLast() }
        return ("\(scheme)://\(u.host)\(port)\(path)", nil)
    }

    private static func alpha(_ c: Unicode.Scalar) -> Bool { (c.value | 0x20) >= 0x61 && (c.value | 0x20) <= 0x7a && c.value < 0x80 }
    private static func digit(_ c: Unicode.Scalar) -> Bool { c.value >= 0x30 && c.value <= 0x39 }
    private static func hex(_ c: Unicode.Scalar) -> Bool { digit(c) || ((c.value | 0x20) >= 0x61 && (c.value | 0x20) <= 0x66 && c.value < 0x80) }

    private static let marks = Set("_-!.~'()*,;:$&+=/@".unicodeScalars)

    /// A URL with a server in it, as RFC 2396 writes one and no looser: a scheme, `//`, an
    /// optional user, a host name, an IPv4 address or a bracketed IPv6 one, an optional port, a
    /// path, and whether a query or a fragment follows. Nil for anything else. Written out so
    /// that the check is the same on every platform and none of it is a library's guess.
    private static func parse(_ text: String) -> Parts? {
        let s = Array(text.unicodeScalars)
        guard let colon = s.firstIndex(of: ":"), colon > 0, alpha(s[0]),
              s[..<colon].allSatisfy({ alpha($0) || digit($0) || $0 == "+" || $0 == "-" || $0 == "." }),
              colon + 2 < s.count, s[colon + 1] == "/", s[colon + 2] == "/" else { return nil }
        let scheme = String(String.UnicodeScalarView(s[..<colon]))
        var i = colon + 3
        let authorityStart = i
        while i < s.count && s[i] != "/" && s[i] != "?" && s[i] != "#" { i += 1 }
        var authority = s[authorityStart..<i]
        var user = false
        if let at = authority.lastIndex(of: "@") {
            guard authority[..<at].allSatisfy({ legal($0, also: "%") && $0 != "/" && $0 != "@" }) else { return nil }
            user = true
            authority = authority[(at + 1)...]
        }
        var host = authority
        var port: Int?
        if authority.first == "[" {
            guard let close = authority.firstIndex(of: "]") else { return nil }
            host = authority[...close]
            let inside = authority[(authority.startIndex + 1)..<close]
            guard inside.filter({ $0 == ":" }).count >= 2, inside.allSatisfy({ hex($0) || $0 == ":" || $0 == "." }) else { return nil }
            let rest = authority[(close + 1)...]
            if !rest.isEmpty {
                guard rest.first == ":", let p = portOf(rest.dropFirst()) else { return nil }
                port = p
            }
        } else if let c = authority.firstIndex(of: ":") {
            host = authority[..<c]
            guard let p = portOf(authority[(c + 1)...]) else { return nil }
            port = p
        }
        if authority.first != "[" && !name(host) { return nil }
        let pathStart = i
        while i < s.count && s[i] != "?" && s[i] != "#" { i += 1 }
        let path = s[pathStart..<i]
        guard escaped(path) else { return nil }
        let tail = s[i...]
        return Parts(scheme: scheme, host: String(String.UnicodeScalarView(host)), user: user, port: port == -1 ? nil : port,
                     path: String(String.UnicodeScalarView(path)), query: !tail.isEmpty)
    }

    /// The digits after a host's colon as a port; -1 for none written, nil for anything else.
    private static func portOf(_ s: ArraySlice<Unicode.Scalar>) -> Int? {
        if s.isEmpty { return -1 }
        guard s.count <= 10, s.allSatisfy(digit), let n = Int(String(String.UnicodeScalarView(s))), n <= Int(Int32.max) else { return nil }
        return n
    }

    /// A host name, labels of letters, digits and inner hyphens with the last one starting with
    /// a letter, or four numbers with dots between them.
    private static func name(_ s: ArraySlice<Unicode.Scalar>) -> Bool {
        var labels = s.split(separator: ".", omittingEmptySubsequences: false)
        if labels.count == 4 && labels.allSatisfy({ (1...3).contains($0.count) && $0.allSatisfy(digit) && (Int(String(String.UnicodeScalarView($0))) ?? 256) <= 255 }) {
            return true
        }
        // A name may end in a dot.
        if labels.count > 1 && labels.last?.isEmpty == true { labels.removeLast() }
        guard let top = labels.last, let lead = top.first, alpha(lead) else { return false }
        return labels.allSatisfy { l in
            guard let first = l.first, let last = l.last, first != "-", last != "-" else { return false }
            return l.allSatisfy { alpha($0) || digit($0) || $0 == "-" }
        }
    }

    /// A character a URL may carry as it is.
    private static func legal(_ c: Unicode.Scalar, also: Unicode.Scalar? = nil) -> Bool {
        if c.value < 0x80 { return alpha(c) || digit(c) || marks.contains(c) || c == also }
        switch c.properties.generalCategory {
        case .control, .spaceSeparator, .lineSeparator, .paragraphSeparator: return false
        default: return true
        }
    }

    /// Legal characters, and every `%` followed by two hex digits.
    private static func escaped(_ s: ArraySlice<Unicode.Scalar>) -> Bool {
        var i = s.startIndex
        while i < s.endIndex {
            if s[i] == "%" {
                guard i + 2 < s.endIndex, hex(s[i + 1]), hex(s[i + 2]) else { return false }
                i += 3
            } else {
                guard legal(s[i]) else { return false }
                i += 1
            }
        }
        return true
    }
}
