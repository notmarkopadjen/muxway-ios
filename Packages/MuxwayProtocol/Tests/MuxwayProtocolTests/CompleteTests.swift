import XCTest
@testable import MuxwayProtocol

final class CompleteTests: XCTestCase {
    private func pane(_ command: String, _ title: String = "") -> Pane {
        Pane(
            host: "alice-laptop", address: "alice-laptop/work/0.0", session: "work", windowIndex: 0, window: "shell",
            paneIndex: 0, paneId: "%0", width: 80, height: 24, title: title, command: command, mode: "write",
            alias: "", activity: 0, attention: nil
        )
    }

    private var claude: Pane { pane("claude", "✳ building") }
    private var shell: Pane { pane("bash") }

    private func assertTaken(_ got: (text: String, caret: Int), _ text: String, _ caret: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(got.text, text, file: file, line: line)
        XCTAssertEqual(got.caret, caret, file: file, line: line)
    }

    func testTheFirstWordIsTakenOnlyWhileItIsTheOneBeingTyped() {
        XCTAssertEqual(Complete.firstWord("/comp", caret: 5), "/comp")
        XCTAssertEqual(Complete.firstWord("  /comp", caret: 7), "/comp")
        XCTAssertEqual(Complete.firstWord("/comp rest", caret: 5), "/comp")
        XCTAssertNil(Complete.firstWord("/comp", caret: 3), "the caret is inside the word")
        XCTAssertNil(Complete.firstWord("git sta", caret: 7), "a second word is not the first")
        XCTAssertNil(Complete.firstWord("/compact ", caret: 9), "a word already ended")
        XCTAssertNil(Complete.firstWord("", caret: 0))
        XCTAssertNil(Complete.firstWord("/comp", caret: 99))
    }

    func testClaudeOffersItsSlashCommandsAndAShellItsStarters() {
        // The command row's own commands come first, then the rest of Claude's.
        XCTAssertEqual(Complete.forPane(claude, text: "/co", caret: 3, recent: []), ["/compact", "/context", "/cost", "/config"])
        XCTAssertEqual(Complete.forPane(claude, text: "/re", caret: 3, recent: []), ["/rename", "/resume", "/review", "/release-notes"])
        XCTAssertEqual(Complete.forPane(shell, text: "cl", caret: 2, recent: []), ["claude", "claude -c", "claude --resume", "clear"])
        XCTAssertEqual(Complete.forPane(pane("codex", "codex"), text: "/ap", caret: 3, recent: []), ["/approvals"])
        XCTAssertEqual(Complete.forPane(pane("agy", "notes"), text: "/g", caret: 2, recent: []), ["/goal", "/grill-me"])
        XCTAssertEqual(
            Complete.forPane(shell, text: "git", caret: 3, recent: ["git push", "git fetch", "ls -l"]),
            ["git status", "git diff", "git log --oneline -20", "git pull", "git push", "git stash", "git stash pop", "git fetch"]
        )
        XCTAssertTrue(Complete.forPane(pane("vim"), text: "cl", caret: 2, recent: []).isEmpty)
        XCTAssertTrue(Complete.forPane(shell, text: "zzz", caret: 3, recent: []).isEmpty)
    }

    func testNothingAPanePrintedIsEverOffered() {
        // The pane's own title and command cannot reach the pool, nor can a line it printed.
        let hostile = pane("rm -rf /", "✳ mxt_secret_token")
        let offered = Complete.forPane(hostile, text: "m", caret: 1, recent: []) + Complete.forPane(hostile, text: "r", caret: 1, recent: [])
        XCTAssertTrue(!offered.contains { $0.contains("mxt_") || $0.contains("rm -rf") })
        // A shell's recent lines are this client's own sends, and they are offered.
        XCTAssertEqual(Complete.forPane(shell, text: "make", caret: 4, recent: ["make check"]), ["make", "make test", "make check"])
    }

    func testAtMostEightAreOffered() {
        XCTAssertEqual(Complete.forPane(claude, text: "/", caret: 1, recent: []).count, Complete.max)
    }

    func testTakingOneLeavesASpaceAndTheCaretAfterIt() {
        assertTaken(Complete.take("/comp", caret: 5, pick: "/compact"), "/compact ", 9)
        assertTaken(Complete.take("  /comp", caret: 7, pick: "/compact"), "  /compact ", 11)
        assertTaken(Complete.take("git rest", caret: 3, pick: "git status"), "git status rest", 11)
    }

    func testAnyWordTwoLettersInGetsTheScreensWordsAfterTheCommands() {
        let words = Complete.screenWords("ls\ndocs/plans/a.md  notes.txt  README\n$ cat docs/plans/a.md\n│ quoted │\nhi there, Alice.")
        XCTAssertEqual(Array(words.prefix(4)), ["Alice", "there", "quoted", "docs/plans/a.md"])
        XCTAssertTrue(!words.contains("ls") && !words.contains("│"))
        XCTAssertEqual(Complete.offers(shell, text: "cat do", caret: 6, recent: [], words: words), [Complete.Offer(text: "docs/plans/a.md", word: true)])
        XCTAssertTrue(!Complete.offers(shell, text: "d", caret: 1, recent: [], words: words).contains { $0.word })
        let first = Complete.offers(claude, text: "/co", caret: 3, recent: [], words: ["/compact-notes.md"])
        XCTAssertEqual(first.first?.word, false)
        XCTAssertTrue(first.contains { $0.text == "/compact-notes.md" && $0.word })
        XCTAssertTrue(Complete.offers(shell, text: "cat docs/plans/a.md", caret: 19, recent: [], words: words).isEmpty)
        XCTAssertEqual(Complete.wordAt("cat do", caret: 6), Complete.At(word: "do", start: 4, first: false))
        XCTAssertNil(Complete.wordAt("cat do", caret: 5))
        assertTaken(Complete.take("cat do", caret: 6, pick: "docs/plans/a.md"), "cat docs/plans/a.md ", 20)
    }
}
