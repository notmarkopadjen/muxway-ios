import Foundation

/// Wheel notches waiting to go: one direction, at the cell the finger was last at.
public final class Notches {
    public let up: Bool
    public var x: Int
    public var y: Int
    public var count: Int

    public init(up: Bool, x: Int, y: Int, count: Int) {
        self.up = up; self.x = x; self.y = y; self.count = count
    }

    public var button: String { up ? "wheelup" : "wheeldown" }
}

/// The notches of a drag gathered while a request is in flight, so a long scroll is a few
/// counted requests. The same direction merges into the last entry up to the protocol's cap,
/// the other direction starts one; past `limit` entries the rest is dropped, which beats
/// scrolling on after the hand has stopped. One thread at a time.
public final class WheelQueue {
    private let limit: Int
    private var pending: [Notches] = []

    public init(limit: Int = 4) { self.limit = limit }

    public var size: Int { pending.count }

    public func add(_ up: Bool, x: Int, y: Int, count: Int = 1) {
        var left = count
        while left > 0 {
            if let last = pending.last, last.up == up, last.count < Input.maxWheel {
                let n = min(left, Input.maxWheel - last.count)
                last.count += n
                last.x = x
                last.y = y
                left -= n
            } else {
                if pending.count >= limit { return }
                let n = min(left, Input.maxWheel)
                pending.append(Notches(up: up, x: x, y: y, count: n))
                left -= n
            }
        }
    }

    public func next() -> Notches? { pending.isEmpty ? nil : pending.removeFirst() }

    public func clear() { pending.removeAll() }
}

/// The one call `Wheel.deliver` makes of a hub's client. `Api` is the one that reaches a hub;
/// a test's recorder is another.
public protocol MouseSender {
    func mouse(_ address: String, button: String, x: Int, y: Int, count: Int, client: String?) async throws
}

public enum Wheel {
    /// Sends the notches: one counted request where the hub takes a count, else one per notch.
    /// A hub from before the field answers bad_input to a count; then the notches go one by one
    /// and false comes back, so the rest of the session skips the count. A bad_input to a single
    /// notch is the pane's and goes through.
    public static func deliver(_ api: MouseSender, address: String, n: Notches, counted: Bool) async throws -> Bool {
        var takes = counted
        if counted && n.count > 1 {
            do {
                try await api.mouse(address, button: n.button, x: n.x, y: n.y, count: n.count, client: nil)
                return true
            } catch let e as ApiError {
                if e.code != "bad_input" { throw e }
            }
            takes = false
        }
        for _ in 0..<max(n.count, 0) { try await api.mouse(address, button: n.button, x: n.x, y: n.y, count: 1, client: nil) }
        return takes
    }
}
