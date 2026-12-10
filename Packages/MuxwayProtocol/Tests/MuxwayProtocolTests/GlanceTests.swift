import XCTest
@testable import MuxwayProtocol

/// The mark and the words every glanceable surface shows for a board.
final class GlanceTests: XCTestCase {
    private let now: Int64 = 1_767_225_600

    private func row(_ n: Int, _ state: Int, kind: String = "") -> Row {
        Row(address: "alice-laptop/work/0.\(n)", name: "pane \(n)", state: state, kind: kind, at: now, text: "")
    }

    private func board(_ rows: [Row], at: Int64? = nil, live: Bool = true) -> Board {
        Board(rows: rows, at: at ?? now, live: live)
    }

    func testWaitingComesBeforeWorkingBeforeQuiet() {
        let b = board([row(1, Board.waiting, kind: "question"), row(2, Board.waiting, kind: "done"), row(3, Board.working), row(4, Board.quiet), row(5, Board.quiet)])
        XCTAssertNil(Glance.problem(b, now: now))
        XCTAssertEqual(Glance.summary(b, problem: nil), "?2")
        XCTAssertEqual(Glance.words(b, problem: nil), "2 waiting of 5")
        let working = board([row(1, Board.working), row(2, Board.quiet)])
        XCTAssertEqual(Glance.summary(working, problem: nil), "⟳1")
        XCTAssertEqual(Glance.words(working, problem: nil), "1 working of 2")
    }

    func testQuietBoardsSayHowManyPanes() {
        XCTAssertEqual(Glance.summary(board([row(1, Board.quiet)]), problem: nil), "✓")
        XCTAssertEqual(Glance.words(board([row(1, Board.quiet)]), problem: nil), "1 pane, quiet")
        XCTAssertEqual(Glance.words(board([row(1, Board.quiet), row(2, Board.quiet)]), problem: nil), "2 panes, quiet")
        XCTAssertEqual(Glance.words(board([]), problem: nil), "no panes")
    }

    func testAProblemTakesTheWordsAndTheMark() {
        let b = board([row(1, Board.waiting, kind: "question")])
        XCTAssertEqual(Glance.problem(Board.empty, now: now), Glance.noBoard)
        XCTAssertEqual(Glance.problem(board([], live: false), now: now), Glance.paused)
        XCTAssertEqual(Glance.problem(board(b.rows, at: now - Board.staleSeconds - 1), now: now), Glance.stale)
        XCTAssertNil(Glance.problem(board(b.rows, at: now - Board.staleSeconds), now: now))
        // No hub at all comes before anything an old board still says.
        XCTAssertEqual(Glance.problem(b, now: now, connected: false), Glance.noHub)
        XCTAssertEqual(Glance.summary(b, problem: Glance.stale), "–", "an old count is never shown as current")
        XCTAssertEqual(Glance.words(b, problem: Glance.stale), "stale")
    }

    func testTheStaleMomentIsOneSecondPastTheLimitAndNeverTraps() {
        let b = board([row(1, Board.quiet)])
        XCTAssertEqual(Glance.staleAt(b), now + Board.staleSeconds + 1)
        XCTAssertNotNil(Glance.problem(b, now: Glance.staleAt(b)))
        XCTAssertNil(Glance.problem(b, now: Glance.staleAt(b) - 1))
        XCTAssertEqual(Glance.staleAt(board([], at: Int64.max - 5)), Int64.max)
    }
}
