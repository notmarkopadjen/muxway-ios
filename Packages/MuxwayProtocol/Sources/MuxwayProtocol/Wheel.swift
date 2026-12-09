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

/// One drag on a pane's body as wheel notches: a notch per row of travel, the part of a row
/// left over kept for the next move. The drag is told its whole travel so far at each move.
/// It is decided once, when it has gone `Wheel.slop` points: mostly sideways, it is not the
/// wheel's (a swipe to the next pane) and gives nothing to the end.
public struct WheelDrag {
    /// A row's height, in the same unit as the travel.
    public let row: Double
    private var vertical: Bool?
    private var used = 0.0

    public init(row: Double) { self.row = row }

    /// The whole notches the travel `dx`, `dy` adds since the last call: above zero the wheel
    /// goes up (the finger went down, older text comes into view), below zero down.
    public mutating func moved(dx: Double, dy: Double) -> Int {
        guard row > 0, dx.isFinite, dy.isFinite else { return 0 }
        if vertical == nil {
            guard max(abs(dx), abs(dy)) >= Wheel.slop else { return 0 }
            vertical = abs(dy) >= abs(dx)
        }
        guard vertical == true else { return 0 }
        let n = ((dy - used) / row).rounded(.towardZero)
        guard abs(n) >= 1, abs(n) < 100_000 else { return 0 }
        used += n * row
        return Int(n)
    }
}

/// The one call `Wheel.deliver` makes of a hub's client. `Api` is the one that reaches a hub;
/// a test's recorder is another.
public protocol MouseSender {
    func mouse(_ address: String, button: String, x: Int, y: Int, count: Int, client: String?) async throws
}

public enum Wheel {
    /// How far a finger travels before a drag on a pane's body is called vertical or sideways.
    public static let slop = 10.0

    /// Whether a vertical drag on the pane's body is the program's wheel: a pane this client
    /// may write whose program asked for the mouse. Anywhere else the body scrolls itself,
    /// through the history the hub sent, and nothing is sent.
    public static func drags(_ pane: Pane?) -> Bool {
        guard let pane else { return false }
        return pane.writable && pane.mouse == true
    }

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
