import XCTest
@testable import MuxwayProtocol

/// The Claude Code lens as the glasses and the feature phone test it, on row indexes.
final class ClaudeLensTests: XCTestCase {
    private let rule = String(repeating: "─", count: 60)
    private let summary = "✻ Crunched for 58s · done 8:36 AM"
    private let notice = "                           ↓ Update installed · Restart to apply"
    private let footer = "  ⏵⏵ auto mode on (shift+tab to cycle) · ← 5 agents"
    private var claude: [String] {
        [" Claude Code v1.0", " /home/alice/demo", "❯ say pong", "● pong", "", summary, "", notice, "\(rule) demo ─", "❯ hi", rule, footer]
    }

    private func rows(_ s: ClaudeLens.Shaped, _ all: [String]) -> (body: [String], pinned: [String]) {
        (s.body.map { all[$0] }, s.pinned.map { all[$0] })
    }

    func testTheTranscriptStaysAndTheTypedBoxIsPinned() throws {
        let (body, pinned) = rows(try XCTUnwrap(ClaudeLens.shape(claude, forced: false)), claude)
        XCTAssertEqual(body, [" Claude Code v1.0", " /home/alice/demo", "❯ say pong", "● pong"])
        XCTAssertEqual(pinned, ["❯ hi"])
    }

    func testAnEmptyBoxAndClaudesHintAreHidden() throws {
        var empty = claude
        empty[9] = "❯ "
        XCTAssertEqual(try XCTUnwrap(ClaudeLens.shape(empty, forced: false)).pinned, [])
        var hint = claude
        hint[9] = "❯ Try \"fix the build\""
        XCTAssertEqual(try XCTUnwrap(ClaudeLens.shape(hint, forced: false)).pinned, [])
    }

    func testAShellIsLeftAloneAndOneRuleIsNotClaude() throws {
        XCTAssertNil(ClaudeLens.shape(["$ ls", "a b c", "$ "], forced: false))
        XCTAssertNil(ClaudeLens.shape(["x", rule, "❯ hi", "y"], forced: false))
        // Forced on a shell with no prompt row: nothing to hide.
        XCTAssertNil(ClaudeLens.shape(["$ ls", "a b c", "done"], forced: true))
        // Forced with a prompt row: the box and what follows it.
        let s = try XCTUnwrap(ClaudeLens.shape(["● pong", "", "❯ hi", footer], forced: true))
        XCTAssertEqual(s.body, [0])
        XCTAssertEqual(s.pinned, [2])
    }

    func testACraftedScreenHidesOnlyItsOwnBottom() throws {
        let many = Array(repeating: rule, count: 1000) + ["❯ typed", rule, "footer"]
        let s = try XCTUnwrap(ClaudeLens.shape(many, forced: false))
        XCTAssertEqual(s.body.count, 999)
        XCTAssertEqual(s.pinned, [1000])
        let wide = ["keep me", String(repeating: "─", count: 400), "❯", String(repeating: "─", count: 400), String(repeating: "x", count: 400)]
        let w = try XCTUnwrap(ClaudeLens.shape(wide, forced: false))
        XCTAssertEqual(w.body, [0])
        XCTAssertTrue(w.pinned.isEmpty)
        // A transcript row that looks like a rule with text is not a rule.
        XCTAssertEqual(ClaudeLens.rule("--- a/file"), false)
        XCTAssertEqual(ClaudeLens.rule("──"), false)
        XCTAssertEqual(ClaudeLens.rule("  ═══  "), true)
        XCTAssertEqual(ClaudeLens.rule(String(repeating: "─", count: 10) + " demo", loose: true), true)
        XCTAssertEqual(ClaudeLens.rule("─── my long session name here", loose: true), false)
    }

    func testTheSummaryRowIsKnownByItsDuration() {
        XCTAssertTrue(ClaudeLens.summary(summary))
        XCTAssertTrue(ClaudeLens.summary("* Puttering... (37s · v 1.6k tokens)"))
        XCTAssertEqual(ClaudeLens.summary("● pong"), false)
        XCTAssertEqual(ClaudeLens.summary("● done at 8:41 PM"), false)
        XCTAssertEqual(ClaudeLens.summary("* 1.6k tokens"), false)
    }

    func testClaudesChoicesAreReadMarkedFirst() {
        let screen = ["● I will run make test", "", "Do you want to proceed?", "  1. Yes", "❯ 2. Yes, and don't ask again for make", "  3. No, and tell Claude what to do differently (esc)", "", rule, "❯ ", rule, footer]
        let c = ClaudeLens.choices(screen)
        XCTAssertEqual(c.map { $0.digit }, ["2", "1", "3"])
        XCTAssertEqual(c.first?.label, "Yes, and don't ask again for make")
        XCTAssertEqual(c.first?.marked, true)
        XCTAssertTrue(ClaudeLens.choices(["$ ls", "1. one", "$ "]).isEmpty)
        XCTAssertTrue(ClaudeLens.choices(["2. two", "3. three"]).isEmpty)
        XCTAssertEqual(ClaudeLens.choices(Array(repeating: "x", count: 30) + ["1. a", "2. b"]).count, 2)
        XCTAssertTrue(ClaudeLens.choices(["1. a", "2. b"] + Array(repeating: "x", count: 30)).isEmpty)
    }
}
