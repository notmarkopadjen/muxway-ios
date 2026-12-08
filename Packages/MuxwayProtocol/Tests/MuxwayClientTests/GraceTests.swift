import XCTest
@testable import MuxwayClient
import MuxwayProtocol

/// The background task named `muxway.follow`: begun when the app is left, ended when it is back,
/// and ended by its expiration handler before the handler returns (the owner's device said
/// "Background task still not ended after expiration handlers were called", 2026-12-08).
@MainActor
final class GraceTests: XCTestCase {
    /// UIApplication's two calls, recorded: which tasks are open, and their handlers.
    final class FakeSystem: GraceSystem {
        var next = 23
        var refuse = false
        /// Calls the handler from inside `begin`, as a system with no time left may.
        var expireAtOnce = false
        private(set) var begun: [Int] = []
        private(set) var ended: [Int] = []
        private(set) var handlers: [Int: () -> Void] = [:]
        var openTasks: [Int] { begun.filter { !ended.contains($0) } }

        func begin(name: String, expired: @escaping () -> Void) -> Int? {
            XCTAssertEqual(name, "muxway.follow")
            if refuse { return nil }
            next += 1
            begun.append(next)
            handlers[next] = expired
            if expireAtOnce { expired() }
            return next
        }

        func end(_ id: Int) {
            XCTAssertTrue(begun.contains(id), "ended a task that was never begun: \(id)")
            XCTAssertFalse(ended.contains(id), "ended task \(id) twice")
            ended.append(id)
        }

        /// The system's time is up for a task: its handler, and then whether it was ended by then.
        func expire(_ id: Int) -> Bool {
            handlers[id]?()
            return ended.contains(id)
        }
    }

    private func make() -> (Grace, FakeSystem, () -> Int) {
        let system = FakeSystem()
        var stops = 0
        let grace = Grace(system: system, name: "muxway.follow", stop: { stops += 1 })
        return (grace, system, { stops })
    }

    func testTheExpirationHandlerEndsTheTaskBeforeItReturnsAndStopsTheWork() {
        let (grace, system, stops) = make()
        XCTAssertTrue(grace.begin())
        let id = system.begun[0]
        XCTAssertEqual(grace.open, id)
        XCTAssertTrue(system.expire(id), "the task is still open when the expiration handler returns")
        XCTAssertEqual(stops(), 1, "the work the task guards was not stopped")
        XCTAssertNil(grace.open)
        XCTAssertEqual(system.openTasks, [])
    }

    func testASecondBeginWhileOneIsOpenAsksForNothing() {
        let (grace, system, _) = make()
        grace.begin()
        grace.begin()
        grace.begin()
        XCTAssertEqual(system.begun.count, 1, "a second task was begun while one was open")
        XCTAssertTrue(system.expire(system.begun[0]))
        XCTAssertEqual(system.openTasks, [])
    }

    func testComingBackEndsTheTaskAndLeavesTheWorkRunning() {
        let (grace, system, stops) = make()
        grace.begin()
        let id = system.begun[0]
        grace.finish()
        XCTAssertEqual(system.ended, [id])
        XCTAssertEqual(stops(), 0, "coming back stopped the work")
        // The handler of the task that was ended comes late: nothing is ended twice or stopped.
        _ = system.expire(id)
        XCTAssertEqual(system.ended, [id])
        XCTAssertEqual(stops(), 0)
        grace.finish()
        XCTAssertEqual(system.ended, [id])
    }

    func testAnOldTasksLateHandlerLeavesTheNewOneAlone() {
        let (grace, system, stops) = make()
        grace.begin()
        let first = system.begun[0]
        grace.finish()
        grace.begin()
        let second = system.begun[1]
        XCTAssertNotEqual(first, second)
        _ = system.expire(first)
        XCTAssertEqual(grace.open, second, "the first task's handler ended the second")
        XCTAssertEqual(stops(), 0)
        XCTAssertTrue(system.expire(second))
        XCTAssertEqual(stops(), 1)
        XCTAssertEqual(system.ended, [first, second])
    }

    func testEveryTaskIsEndedExactlyOnceAcrossLeavingAndComingBack() {
        let (grace, system, stops) = make()
        for round in 0..<20 {
            grace.begin()
            if round % 3 == 0 { _ = system.expire(system.begun.last!) }
            if round % 2 == 0 { grace.begin() }
            grace.finish()
            grace.expire()
        }
        XCTAssertEqual(system.openTasks, [])
        XCTAssertEqual(Set(system.ended).count, system.begun.count)
        XCTAssertEqual(stops(), 7, "the work stops once per expired task (rounds 0, 3, … 18)")
    }

    func testARefusedTaskStopsTheWorkAtOnce() {
        let (grace, system, stops) = make()
        system.refuse = true
        XCTAssertFalse(grace.begin())
        XCTAssertNil(grace.open)
        XCTAssertEqual(stops(), 1)
        grace.finish()
        XCTAssertEqual(system.ended, [])
    }

    func testAHandlerThatComesBeforeBeginReturnsStillEndsTheTask() {
        let (grace, system, stops) = make()
        system.expireAtOnce = true
        XCTAssertFalse(grace.begin())
        XCTAssertNil(grace.open)
        XCTAssertEqual(system.openTasks, [])
        XCTAssertEqual(stops(), 1)
    }

    /// The app does not wait for the system: when its own limit is up, the work stops and the task
    /// ends, before UIKit's 30 s warning and before the expiration handler.
    func testTheTaskEndsItselfWhenItsLimitIsUp() async {
        let system = FakeSystem()
        var stops = 0
        let grace = Grace(system: system, name: "muxway.follow", limit: .milliseconds(50)) { stops += 1 }
        grace.begin()
        let id = system.begun[0]
        for _ in 0..<200 where grace.open != nil { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(grace.open, "the task was not ended at its limit")
        XCTAssertEqual(system.ended, [id])
        XCTAssertEqual(stops, 1)
        // The system's handler after that does nothing.
        _ = system.expire(id)
        XCTAssertEqual(system.ended, [id])
        XCTAssertEqual(stops, 1)
    }

    /// Coming back before the limit: the limit is called off, nothing is stopped later.
    func testComingBackCallsTheLimitOff() async {
        let system = FakeSystem()
        var stops = 0
        let grace = Grace(system: system, name: "muxway.follow", limit: .milliseconds(50)) { stops += 1 }
        grace.begin()
        grace.finish()
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(stops, 0)
        XCTAssertEqual(system.ended.count, 1)
        // Left again: a new limit for the new task only.
        grace.begin()
        for _ in 0..<200 where grace.open != nil { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(stops, 1)
        XCTAssertEqual(system.openTasks, [])
    }

    /// The model's side: the hubs are followed while the grace lasts, not after it, and again
    /// when the app is back.
    func testTheHubsAreFollowedUntilTheTimeIsUpAndAgainWhenTheAppIsBack() async {
        let model = AppModel(tokens: MemoryTokens(), store: MemoryStore(), debug: false, model: "iPhone",
                             userAgent: "muxway-ios/test", transport: FixtureHub("demo"))
        XCTAssertNil(model.saveHub(id: nil, name: "home", url: FixtureHub.url, token: FixtureHub.token))
        let system = FakeSystem()
        let grace = Grace(system: system, name: "muxway.follow") { model.stop() }
        model.start()
        XCTAssertTrue(model.following)
        // Left: still followed.
        grace.begin()
        XCTAssertTrue(model.following)
        XCTAssertTrue(model.conns.allSatisfy { $0.followTask != nil })
        // The time is up: nothing is followed, and the task is ended.
        XCTAssertTrue(system.expire(system.begun[0]))
        XCTAssertFalse(model.following)
        XCTAssertTrue(model.conns.allSatisfy { $0.followTask == nil })
        // Back in front.
        model.start()
        grace.finish()
        XCTAssertTrue(model.following)
        // Left and back within the grace: followed throughout, and the task ended.
        grace.begin()
        grace.finish()
        model.start()
        XCTAssertTrue(model.following)
        XCTAssertEqual(system.openTasks, [])
        model.stop()
    }
}
