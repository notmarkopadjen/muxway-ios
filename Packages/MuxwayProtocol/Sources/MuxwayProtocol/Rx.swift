import Foundation

/// A regular expression with the handful of calls the rules need. ICU's syntax, which is what
/// the other clients' patterns are written in; `[0-9]` is written out, since `\d` is every
/// script's digits here.
public struct Rx: @unchecked Sendable {
    private let re: NSRegularExpression
    private let whole: NSRegularExpression

    public struct Match: Equatable {
        public let value: String
        public let range: Range<String.Index>
        /// Group 0 is the whole match; a group that did not take part is nil.
        public let groups: [String?]
    }

    public init(_ pattern: String, ignoreCase: Bool = false, multiline: Bool = false) {
        var options: NSRegularExpression.Options = []
        if ignoreCase { options.insert(.caseInsensitive) }
        if multiline { options.insert(.anchorsMatchLines) }
        // A pattern is a constant of this package: one that does not compile is a bug found by the first test.
        re = try! NSRegularExpression(pattern: pattern, options: options)
        whole = try! NSRegularExpression(pattern: "\\A(?:" + pattern + ")\\z", options: options)
    }

    /// The whole of `s` matches.
    public func matches(_ s: String) -> Bool {
        whole.firstMatch(in: s, options: [], range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Some part of `s` matches.
    public func contains(_ s: String) -> Bool { find(s) != nil }

    public func find(_ s: String, from: String.Index? = nil) -> Match? {
        let start = from ?? s.startIndex
        guard let m = re.firstMatch(in: s, options: [], range: NSRange(start..., in: s)) else { return nil }
        return Rx.match(m, s)
    }

    public func findAll(_ s: String) -> [Match] {
        re.matches(in: s, options: [], range: NSRange(s.startIndex..., in: s)).compactMap { Rx.match($0, s) }
    }

    /// Every match replaced; `template` takes `$1` for a group and `\$` for a dollar.
    public func replace(_ s: String, with template: String) -> String {
        re.stringByReplacingMatches(in: s, options: [], range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }

    /// Every match replaced by what `transform` makes of it.
    public func replace(_ s: String, _ transform: (Match) -> String) -> String {
        var out = ""
        var at = s.startIndex
        for m in findAll(s) {
            out += s[at..<m.range.lowerBound]
            out += transform(m)
            at = m.range.upperBound
        }
        out += s[at...]
        return out
    }

    public func split(_ s: String) -> [String] {
        var out: [String] = []
        var at = s.startIndex
        for m in findAll(s) {
            out.append(String(s[at..<m.range.lowerBound]))
            at = m.range.upperBound
        }
        out.append(String(s[at...]))
        return out
    }

    private static func match(_ m: NSTextCheckingResult, _ s: String) -> Match? {
        guard let r = Range(m.range, in: s) else { return nil }
        var groups: [String?] = []
        for i in 0..<m.numberOfRanges {
            let g = m.range(at: i)
            if g.location == NSNotFound { groups.append(nil) } else { groups.append(Range(g, in: s).map { String(s[$0]) }) }
        }
        return Match(value: String(s[r]), range: r, groups: groups)
    }
}
