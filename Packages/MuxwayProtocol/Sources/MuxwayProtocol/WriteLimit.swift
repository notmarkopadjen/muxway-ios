import Foundation

/// The limit on writes that start outside the app's own screen (the watch, a voice answer):
/// one a second, ten a minute. A value, so whoever holds it says on which actor it lives.
public struct WriteLimit: Equatable, Sendable {
    public static let perMinute = 10
    public static let apartMs: Int64 = 1_000

    private var writes: [Int64] = []

    public init() {}

    /// How long before `now` a write at `at` was; nil when the two are too far apart to say.
    private static func age(_ now: Int64, _ at: Int64) -> Int64? {
        let (d, over) = now.subtractingReportingOverflow(at)
        return over ? nil : d
    }

    /// Whether a write may go at `now` (milliseconds); a write that may is counted. A clock that
    /// went back forgets nothing: only a write known to be a minute old is dropped.
    public mutating func take(_ now: Int64) -> Bool {
        writes.removeAll { (WriteLimit.age(now, $0) ?? 0) >= 60_000 }
        if writes.count >= WriteLimit.perMinute { return false }
        if let last = writes.last, (WriteLimit.age(now, last) ?? 0) < WriteLimit.apartMs { return false }
        writes.append(now)
        return true
    }
}
