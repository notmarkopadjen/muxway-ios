import XCTest
@testable import MuxwayProtocol

final class LensTests: XCTestCase {
    private let now: Int64 = 1_767_225_600

    private func pane(_ command: String, _ title: String, _ kind: String? = nil, doneAt: Int64 = 0, later: Bool = false, alias: String = "", cwd: String? = nil) -> Pane {
        Pane(
            host: "alice-laptop", address: "alice-laptop/work/0.0", session: "work", windowIndex: 0, window: "claude",
            paneIndex: 0, paneId: "%1", width: 96, height: 28, title: title, command: command, mode: "write",
            alias: alias, activity: now, attention: kind.map { Attention(kind: $0, at: now, text: "") }, cwd: cwd, later: later, doneAt: doneAt
        )
    }

    private func described(_ agent: Lens.Agent?, _ name: String, _ status: String) -> Lens.Description {
        Lens.Description(agent: agent, name: name, status: status)
    }

    func testATurnThatEndedIsDoneUnderWaitingAndWorkingAndOnlyForANamedHarness() {
        let done = pane("claude", "✳ fixing the build", doneAt: now)
        XCTAssertEqual(Lens.status(done, lastKind: nil, changed: false), Lens.Status.done)
        XCTAssertEqual(Lens.glyph(Lens.Status.done, nil), "✓")
        XCTAssertEqual(Lens.word(Lens.Status.done, nil), "done")
        // Waiting and working come first; the mark stays underneath until the harness works again.
        XCTAssertEqual(Lens.status(pane("claude", "", "permission", doneAt: now), lastKind: nil, changed: false), Lens.Status.waiting)
        XCTAssertEqual(Lens.status(done, lastKind: "working", changed: false), Lens.Status.working)
        XCTAssertEqual(Lens.status(done, lastKind: nil, changed: true), Lens.Status.working)
        // An idle notice over a screen that still moves is working, as before.
        XCTAssertEqual(Lens.status(pane("claude", "", "idle", doneAt: now), lastKind: nil, changed: true), Lens.Status.working)
        // Later is the owner's and wins; a plain shell is no harness; no done_at, no mark.
        var parked = done
        parked.later = true
        XCTAssertEqual(Lens.status(parked, lastKind: nil, changed: false), Lens.Status.later)
        XCTAssertEqual(Lens.status(pane("bash", "alice@laptop: ~", doneAt: now), lastKind: nil, changed: false), Lens.Status.quiet)
        XCTAssertEqual(Lens.status(pane("claude", ""), lastKind: nil, changed: false), Lens.Status.quiet)
        // It calls for nothing: the watch's board counts it quiet.
        let board = Board.rank([done], at: now, withText: false) { Lens.status($0, lastKind: nil, changed: false) }
        XCTAssertEqual(board.rows.map { $0.state }, [Board.quiet])
        XCTAssertEqual(board.waiting, 0)
    }

    func testClaudeIsRecognisedByCommandOrTitle() {
        XCTAssertTrue(Lens.isClaude(pane("claude", "")))
        XCTAssertTrue(Lens.isClaude(pane("node", "✳ muxway")))
        XCTAssertFalse(Lens.isClaude(pane("bash", "alice@laptop: ~")))
        // A known shell is never a harness, whatever the title still says (muxway#518).
        for shell in ["bash", "zsh", "fish", "sh", "dash", "ash", "ksh", "tcsh", "csh"] {
            XCTAssertNil(Lens.agent(pane(shell, "✳ add an index")), shell)
            XCTAssertEqual(Lens.status(pane(shell, "✳ add an index", doneAt: 5), lastKind: "working", changed: true), Lens.Status.quiet, shell)
        }
        XCTAssertTrue(Lens.isClaude(pane("2.1.0", "✳ add an index")))
    }

    func testEveryHarnessIsNamedByItsCommandOrItsTitleUnderAnInterpreter() {
        XCTAssertEqual(Lens.agent(pane("codex", "codex")), Lens.Agent.codex)
        XCTAssertEqual(Lens.agent(pane("agy", "notes")), Lens.Agent.antigravity)
        XCTAssertEqual(Lens.agent(pane("node", "Gemini CLI")), Lens.Agent.gemini)
        XCTAssertEqual(Lens.agent(pane("node", "antigravity · fix")), Lens.Agent.antigravity)
        XCTAssertEqual(Lens.agent(pane("bun", "GitHub Copilot")), Lens.Agent.copilot)
        XCTAssertNil(Lens.agent(pane("bash", "gemini")))
        XCTAssertNil(Lens.agent(pane("node", "server")))
        let byCommand: [(String, Lens.Agent)] = [
            ("opencode", .opencode), ("copilot", .copilot), ("aider", .aider), ("goose", .goose), ("amp", .amp), ("cursor-agent", .cursor),
        ]
        for (command, agent) in byCommand {
            XCTAssertEqual(Lens.agent(pane(command, "")), agent, command)
        }
        XCTAssertEqual(Lens.describe(pane("codex", "codex")), described(.codex, "Codex", ""))
        XCTAssertEqual(Lens.describe(pane("codex", "Codex")), described(.codex, "Codex", ""))
        XCTAssertEqual(Lens.describe(pane("opencode", "muxway")), described(.opencode, "OpenCode", "muxway"))
        XCTAssertEqual(Lens.describe(pane("agy", "notes")), described(.antigravity, "Antigravity", "notes"))
        XCTAssertEqual(Lens.tab(pane("codex", "codex")), "Codex")
        XCTAssertEqual(Lens.tab(pane("agy", "notes")), "notes")
        XCTAssertEqual(Lens.name(pane("agy", "notes")), "Antigravity · notes")
    }

    func testAWorkingEventOrAChangingScreenMeansWorkingForAnAgentOnly() {
        XCTAssertEqual(Lens.status(pane("claude", "✳ x"), lastKind: "working", changed: false), Lens.Status.working)
        XCTAssertEqual(Lens.status(pane("claude", "✳ x"), lastKind: nil, changed: true), Lens.Status.working)
        XCTAssertEqual(Lens.status(pane("codex", "codex"), lastKind: "working", changed: false), Lens.Status.working)
        XCTAssertEqual(Lens.status(pane("agy", "notes"), lastKind: nil, changed: true), Lens.Status.working)
        XCTAssertEqual(Lens.status(pane("claude", "✳ x"), lastKind: "done", changed: false), Lens.Status.quiet)
        XCTAssertEqual(Lens.status(pane("claude", "✳ x"), lastKind: nil, changed: false), Lens.Status.quiet)
        XCTAssertEqual(Lens.status(pane("bash", ""), lastKind: "working", changed: true), Lens.Status.quiet)
        XCTAssertEqual(Lens.glyph(Lens.Status.working, nil), "⟳")
        XCTAssertEqual(Lens.word(Lens.Status.working, nil), "working")
        XCTAssertNil(Lens.glyph(Lens.Status.quiet, nil))
        XCTAssertNil(Lens.word(Lens.Status.quiet, nil))
    }

    func testANotificationIsWaitingWhateverElseHappened() {
        XCTAssertEqual(Lens.status(pane("claude", "✳ x", "permission"), lastKind: "working", changed: true), Lens.Status.waiting)
        XCTAssertEqual(Lens.status(pane("bash", "", "done"), lastKind: nil, changed: false), Lens.Status.waiting)
        XCTAssertEqual(Lens.glyph(Lens.Status.waiting, "permission"), "!")
        XCTAssertEqual(Lens.glyph(Lens.Status.waiting, "question"), "?")
        XCTAssertEqual(Lens.glyph(Lens.Status.waiting, "idle"), "z")
        XCTAssertEqual(Lens.glyph(Lens.Status.waiting, "done"), "✓")
        XCTAssertEqual(Lens.glyph(Lens.Status.waiting, "surprise"), "!")
        XCTAssertEqual(Lens.word(Lens.Status.waiting, "permission"), "permission")
        XCTAssertEqual(Lens.word(Lens.Status.waiting, nil), "waiting")
    }

    func testAChangeThisClientCausedIsNotTheProgramWorking() {
        let now: Int64 = 1_767_225_600
        XCTAssertEqual(Lens.changeCounts(firstRead: true, ownAt: 0, at: now), false)
        XCTAssertEqual(Lens.changeCounts(firstRead: false, ownAt: now, at: now), false)
        XCTAssertEqual(Lens.changeCounts(firstRead: false, ownAt: now - 2, at: now), false)
        XCTAssertEqual(Lens.changeCounts(firstRead: false, ownAt: now - 3, at: now), true)
        XCTAssertEqual(Lens.changeCounts(firstRead: false, ownAt: 0, at: now), true)
    }

    func testAnIdleNoticeWhileTheScreenMovesIsWorking() {
        XCTAssertEqual(Lens.status(pane("claude", "✳ x", "idle"), lastKind: nil, changed: true), Lens.Status.working)
        XCTAssertEqual(Lens.status(pane("claude", "✳ x", "idle"), lastKind: "working", changed: false), Lens.Status.waiting)
        XCTAssertEqual(Lens.status(pane("claude", "✳ x", "question"), lastKind: nil, changed: true), Lens.Status.waiting)
        XCTAssertEqual(Lens.status(pane("bash", "", "idle"), lastKind: nil, changed: true), Lens.Status.waiting)
        XCTAssertEqual(Lens.status(pane("codex", "codex", "idle"), lastKind: nil, changed: true), Lens.Status.working)
    }

    func testClaudeIsNamedWithItsCodenameAndAnythingElseByItsCommand() {
        XCTAssertEqual(Lens.describe(pane("claude", "✳ muxway android")), described(.claude, "Claude", "muxway android"))
        XCTAssertEqual(Lens.describe(pane("node", "✻ fixing the build")), described(.claude, "Claude", "fixing the build"))
        XCTAssertEqual(Lens.describe(pane("claude", "claude")), described(.claude, "Claude", ""))
        XCTAssertEqual(Lens.describe(pane("vim", "notes.md")), described(nil, "vim", "notes.md"))
        XCTAssertEqual(Lens.describe(pane("bash", "bash")), described(nil, "bash", ""))
        XCTAssertEqual(Lens.describe(pane("", "")), described(nil, "work/0.0", ""))
        XCTAssertEqual(Lens.name(pane("claude", "✳ muxway android")), "Claude · muxway android")
        XCTAssertEqual(Lens.name(pane("bash", "alice@laptop: ~")), "bash · alice@laptop: ~")
        // A title outlives the program that wrote it: a shell Claude has left is a shell.
        XCTAssertEqual(Lens.name(pane("bash", "✳")), "bash · ✳")
        XCTAssertEqual(Lens.name(pane("2.1.0", "✳")), "Claude")
        XCTAssertEqual(Lens.name(pane("bash", "")), "bash")
        XCTAssertEqual(Lens.tab(pane("claude", "✳ muxway android")), "muxway android")
        XCTAssertEqual(Lens.tab(pane("claude", "")), "Claude")
        XCTAssertEqual(Lens.tab(pane("vim", "notes.md")), "vim · notes.md")
        XCTAssertEqual(pane("vim", "notes.md").place, "alice-laptop/work/0.0")
    }

    func testAnAliasIsTheNameAndWhatTheProgramSaysBecomesTheStatus() {
        let claude = pane("claude", "✳ fixing the build", alias: "review")
        XCTAssertEqual(Lens.describe(claude), described(.claude, "review", "fixing the build"))
        XCTAssertEqual(Lens.name(claude), "review · fixing the build")
        XCTAssertEqual(Lens.tab(claude), "review")
        XCTAssertEqual(Lens.describe(pane("codex", "codex", alias: "codex-1")), described(.codex, "codex-1", ""))
        let vim = pane("vim", "notes.md", alias: "notes")
        XCTAssertEqual(Lens.describe(vim), described(nil, "notes", "vim · notes.md"))
        XCTAssertEqual(Lens.name(vim), "notes · vim · notes.md")
        XCTAssertEqual(Lens.tab(vim), "notes")
        XCTAssertEqual(Lens.describe(pane("bash", "bash", alias: "build")), described(nil, "build", "bash"))
        XCTAssertEqual(Lens.tab(pane("bash", "bash", alias: "build")), "build")
    }

    func testATypedNameBecomesAnAliasAndTheFolderIsThePathsLastSegment() {
        XCTAssertEqual(Lens.aliasOf("Fix Tests"), "fix-tests")
        XCTAssertEqual(Lens.aliasOf("a_b"), "a-b")
        XCTAssertEqual(Lens.aliasOf("réview"), "rview")
        XCTAssertEqual(Lens.aliasOf(String(repeating: "a", count: 40)), String(repeating: "a", count: 32))
        XCTAssertEqual(Lens.aliasOf("$(id)"), "id")
        XCTAssertTrue(Lens.alias.matches(""))
        XCTAssertTrue(Lens.alias.matches("fix-tests"))
        XCTAssertFalse(Lens.alias.matches("Review"))
        XCTAssertFalse(Lens.alias.matches("a b"))
        XCTAssertFalse(Lens.alias.matches(String(repeating: "a", count: 33)))
        XCTAssertEqual(Lens.folder(pane("claude", "✳ x", cwd: "/home/alice/work")), "work")
        XCTAssertEqual(Lens.folder(pane("bash", "", cwd: "/home/alice/work/")), "work")
        XCTAssertEqual(Lens.folder(pane("bash", "", cwd: "/")), "/")
        XCTAssertNil(Lens.folder(pane("bash", "")))
    }

    func testAParkedPaneIsLaterWhateverWaitsOrWorksUnderneath() {
        XCTAssertEqual(Lens.status(pane("claude", "✳ x", "permission", later: true), lastKind: "working", changed: true), Lens.Status.later)
        XCTAssertEqual(Lens.status(pane("bash", "", later: true), lastKind: nil, changed: false), Lens.Status.later)
        XCTAssertEqual(Lens.status(pane("bash", "", "done"), lastKind: nil, changed: false), Lens.Status.waiting)
        XCTAssertEqual(Lens.glyph(Lens.Status.later, "permission"), "☾")
        XCTAssertEqual(Lens.word(Lens.Status.later, "permission"), "later")
    }
}
