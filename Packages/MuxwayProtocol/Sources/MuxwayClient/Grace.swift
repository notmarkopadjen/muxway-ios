import Foundation

/// What the system offers an app that was left: time to finish what it was doing. On iOS it is
/// `UIApplication.beginBackgroundTask(withName:expirationHandler:)` and `endBackgroundTask(_:)`;
/// the app hands those in, so the bookkeeping below is built and tested without UIKit.
@MainActor
public protocol GraceSystem: AnyObject {
    /// Asks for time. `expired` is called on the main thread when the time is up. Nil: refused.
    func begin(name: String, expired: @escaping () -> Void) -> Int?
    func end(_ id: Int)
}

/// The moment iOS grants after the app is left, in which the hubs are still followed.
///
/// The owner's device said, 27 s after the app was left: "Background task still not ended
/// after expiration handlers were called … This app will likely be terminated by the system"
/// (Xcode's console, 2026-12-08). The expiration handler had only queued the work of ending
/// it, and a second `begin` while one was open lost the first one's identifier. Here:
/// - at most one task is open: `begin` while one is open asks for nothing;
/// - the expiration handler stops the work and ends the task before it returns, on the main
///   thread, and only for the task it was given with (a late handler of an ended task does
///   nothing);
/// - `finish` (the app is back in front) ends the task and leaves the work running;
/// - every task that was begun is ended exactly once;
/// - the app does not wait for the system: after `limit` (25 s, under the half minute iOS grants
///   and under the 30 s after which UIKit says "Background Task … was created over 30 seconds
///   ago … this creates a risk of termination") it stops the work and ends the task itself, so
///   the expiration handler is the fallback, not the plan.
@MainActor
public final class Grace {
    private let system: GraceSystem
    private let name: String
    private let stop: () -> Void
    private let limit: Duration
    private var deadline: Task<Void, Never>?
    /// The open task's identifier, nil while none is open.
    public private(set) var open: Int?
    /// Which `begin` the open task is: a handler carries the one it was given with.
    private var generation = 0
    /// Set when the handler came before `begin` had the identifier back.
    private var expiredEarly = false

    /// `stop` ends the work the task guards: called when the time is up, never by `finish`.
    public init(system: GraceSystem, name: String, limit: Duration = .seconds(25), stop: @escaping () -> Void) {
        self.system = system
        self.name = name
        self.limit = limit
        self.stop = stop
    }

    /// The app was left: asks for time, unless a task is open already. False when the system
    /// refused, or the time was up before it was granted: the work is stopped then.
    @discardableResult
    public func begin() -> Bool {
        if open != nil { return true }
        generation &+= 1
        let mine = generation
        expiredEarly = false
        let id = system.begin(name: name) { [weak self] in
            // UIKit calls the handler on the main thread; it must end the task before it returns.
            MainActor.assumeIsolated { self?.expired(mine) }
        }
        guard let id else { stop(); return false }
        open = id
        if expiredEarly { expire(); return false }
        let limit = limit
        deadline = Task { [weak self] in
            try? await Task.sleep(for: limit)
            guard !Task.isCancelled else { return }
            self?.expired(mine)
        }
        return true
    }

    /// The app is back in front: the task ends, and the work goes on.
    public func finish() {
        deadline?.cancel()
        deadline = nil
        guard let id = open else { return }
        open = nil
        system.end(id)
    }

    /// The time is up: the work stops and the task ends, now.
    public func expire() {
        guard open != nil else { return }
        stop()
        finish()
    }

    private func expired(_ which: Int) {
        guard which == generation else { return }
        if open == nil { expiredEarly = true; return }
        expire()
    }
}
