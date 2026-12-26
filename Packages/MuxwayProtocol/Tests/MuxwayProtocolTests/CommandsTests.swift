import XCTest
@testable import MuxwayProtocol

final class CommandsTests: XCTestCase {
    private func pane(_ command: String, _ title: String) -> Pane {
        Pane(
            host: "alice-laptop", address: "alice-laptop/work/0.0", session: "work", windowIndex: 0, window: "shell",
            paneIndex: 0, paneId: "%0", width: 80, height: 24, title: title, command: command, mode: "write",
            alias: "", activity: 0, attention: nil
        )
    }

    func testAShellClaudeHasLeftGetsTheShellsRowNotClaudes() throws {
        // The pane's command is the shell again; the title Claude wrote is still there.
        let (kind, row) = try XCTUnwrap(Commands.forPane(pane("bash", "✳ add an index"), recent: ["make deploy"]))
        XCTAssertEqual(kind, Commands.Kind.shell)
        XCTAssertFalse(row.contains { $0.text.hasPrefix("/") })
        XCTAssertEqual(row.last?.text, "make deploy")
        // Under a version number, as Claude Code sometimes runs, the spark still names it.
        XCTAssertEqual(Commands.forPane(pane("2.1.0", "✳ add an index"), recent: [])?.kind, Commands.Kind.claude)
    }

    func testClaudeGetsSlashCommandsSentWholeOrFilledWithASpace() throws {
        let (kind, row) = try XCTUnwrap(Commands.forPane(pane("node", "✳ building"), recent: []))
        XCTAssertEqual(kind, Commands.Kind.claude)
        for c in row {
            XCTAssertTrue(c.text.hasPrefix("/"), c.text)
            if c.send {
                XCTAssertEqual(c.text.trimmingCharacters(in: .whitespacesAndNewlines), c.text)
            } else {
                XCTAssertTrue(c.text.hasSuffix(" ") && !c.text.hasSuffix("  "), c.text)
            }
        }
        XCTAssertEqual(row.first { $0.label == "/rename" }?.send, false)
        XCTAssertEqual(Commands.forPane(pane("claude", "claude"), recent: [])?.kind, Commands.Kind.claude)
        // The browser's row: nine named in the guideline and sixteen more, each with a tone.
        XCTAssertEqual(row.count, 24)
        XCTAssertEqual(row.prefix(9).map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }, ["/clear", "/exit", "/compact", "/rename", "/model", "/resume", "/usage", "/context", "/help"])
        XCTAssertEqual(row.first { $0.text == "/clear" }?.tone, Commands.Tone.danger)
        XCTAssertEqual(row.first { $0.text == "/resume" }?.tone, Commands.Tone.start)
        XCTAssertEqual(row.first { $0.text == "/help" }?.tone, Commands.Tone.info)
        XCTAssertEqual(row.first { $0.text == "/compact" }?.tone, Commands.Tone.act)
    }

    func testCodexAndAntigravityGetTheirOwnSlashCommands() throws {
        let (kind, row) = try XCTUnwrap(Commands.forPane(pane("codex", "codex"), recent: []))
        XCTAssertEqual(kind, Commands.Kind.codex)
        XCTAssertEqual(row.prefix(4).map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }, ["/new", "/quit", "/compact", "/model"])
        XCTAssertEqual(row.first { $0.label == "/mention" }?.send, false)
        let (k2, agy) = try XCTUnwrap(Commands.forPane(pane("agy", "notes"), recent: []))
        XCTAssertEqual(k2, Commands.Kind.antigravity)
        XCTAssertEqual(agy.count, 22)
        XCTAssertEqual(agy.first { $0.text == "/rewind" }?.tone, Commands.Tone.danger)
        XCTAssertEqual(agy.first { $0.label == "/plan" }?.send, false)
        XCTAssertNil(Commands.forPane(pane("opencode", "x"), recent: []))
        XCTAssertEqual(try XCTUnwrap(Commands.shell.first { $0.text == "codex" }).agent, Lens.Agent.codex)
        XCTAssertEqual(try XCTUnwrap(Commands.shell.first { $0.text == "agy" }).agent, Lens.Agent.antigravity)
        XCTAssertEqual(try XCTUnwrap(Commands.shell.first { $0.text == "claude -c" }).agent, Lens.Agent.claude)
        XCTAssertNil(try XCTUnwrap(Commands.shell.first { $0.text == "exit" }).agent)
    }

    func testTheShellsStartersAreTheBrowsersWithTheirTones() {
        XCTAssertEqual(Commands.shell.count, 29)
        XCTAssertEqual(Commands.shell.first { $0.text == "exit" }?.tone, Commands.Tone.danger)
        XCTAssertEqual(Commands.shell.first { $0.text == "claude -c" }?.tone, Commands.Tone.start)
        XCTAssertEqual(Commands.shell.first { $0.text == "git status" }?.tone, Commands.Tone.info)
        XCTAssertEqual(Commands.shell.first { $0.text == "make test" }?.tone, Commands.Tone.act)
        for c in ["git pull", "make", "npm test", "docker ps", "tmux ls"] { XCTAssertTrue(Commands.shell.contains { $0.text == c }, c) }
        XCTAssertEqual(Input.group("C-c"), Input.Group.ctrl)
        XCTAssertEqual(Input.group("PageUp"), Input.Group.nav)
        XCTAssertEqual(Input.group("F12"), Input.Group.fn)
        XCTAssertEqual(Input.group("BTab"), Input.Group.edit)
    }

    func testAShellGetsItsCommandsExitFirstAndOtherProgramsNothing() throws {
        XCTAssertTrue(Commands.isShell("bash"))
        XCTAssertTrue(Commands.isShell("zsh"))
        XCTAssertFalse(Commands.isShell("vim"))
        let (kind, row) = try XCTUnwrap(Commands.forPane(pane("bash", "bash"), recent: []))
        XCTAssertEqual(kind, Commands.Kind.shell)
        XCTAssertEqual(row.first?.text, "exit")
        XCTAssertTrue(row.allSatisfy { $0.send })
        XCTAssertNil(Commands.forPane(pane("vim", "notes.md"), recent: []))
    }

    func testRecentLinesFollowTheFixedOnesNewestFirstWithoutRepeats() throws {
        var recent: [String] = []
        for l in ["make test", "  ls  ", "git status", "make test", "", String(repeating: "x", count: 201)] { recent = Commands.remembered(recent, line: l) }
        XCTAssertEqual(recent, ["make test", "git status", "ls"])
        // Lines that are starters already are not listed twice; the others follow the starters.
        XCTAssertEqual(try XCTUnwrap(Commands.forPane(pane("bash", "bash"), recent: recent)).commands.dropFirst(Commands.shell.count).map { $0.text }, [])
        let row = try XCTUnwrap(Commands.forPane(pane("bash", "bash"), recent: Commands.remembered(recent, line: "make check"))).commands
        XCTAssertEqual(row.dropFirst(Commands.shell.count).map { $0.text }, ["make check"])
        let long = String(repeating: "y", count: 40)
        let last = try XCTUnwrap(try XCTUnwrap(Commands.forPane(pane("sh", ""), recent: [long])).commands.last)
        XCTAssertEqual(last.text, long)
        XCTAssertEqual(last.label.utf16.count, 24)
        XCTAssertTrue(last.label.hasSuffix("…"))
    }

    func testALineThatMayCarryASecretIsNotRemembered() {
        let secret = [
            "curl -H 'Authorization: Bearer abc' https://hub.example.com",
            "muxway hub token create --name phone",
            "mysql -u alice --password=hunter2",
            "cat /etc/passwd",
            "echo mxt_" + String(repeating: "A", count: 43),
            "vault read secret/app",
            "export API_KEY=abc", "OPENAI_API_KEY=abc ./run", "export HOME=/tmp", "FOO=bar make",
            "mysql -u root -p hunter2", "curl -u a:b https://example.com/",
        ]
        for l in secret { XCTAssertTrue(Commands.looksSecret(l), l) }
        for l in ["make test", "git status", "ls -la", "echo a=b", "lowercase=1 run", "cd ~/work"] { XCTAssertFalse(Commands.looksSecret(l), l) }
        var recent: [String] = []
        for l in ["make test"] + secret { recent = Commands.remembered(recent, line: l) }
        XCTAssertEqual(recent, ["make test"])
    }

    func testTheListIsBounded() throws {
        var recent: [String] = []
        for i in 0..<(Commands.storeMax + 3) { recent = Commands.remembered(recent, line: "cmd \(i)") }
        XCTAssertEqual(recent.count, Commands.storeMax)
        XCTAssertEqual(recent.first, "cmd \(Commands.storeMax + 2)")
        // The row shows the first eight of them.
        let row = try XCTUnwrap(Commands.forPane(pane("bash", "bash"), recent: recent)).commands
        XCTAssertEqual(row.count - Commands.shell.count, Commands.recentMax)
        XCTAssertEqual(row[Commands.shell.count].text, "cmd \(Commands.storeMax + 2)")
    }

    func testADatabaseClientsPasswordAndAUserPasswordPairAreSecretsToo() {
        for l in ["mysql -u root -p hunter2", "psql -h db -U a -ppw", "curl -u a:b https://example.com/", "mongosh --host x -p x", "sshpass -p x ssh host"] {
            XCTAssertTrue(Commands.looksSecret(l), l)
        }
        for l in ["ls -p", "git log -p", "grep -u a", "echo a:b"] { XCTAssertFalse(Commands.looksSecret(l), l) }
    }
}
