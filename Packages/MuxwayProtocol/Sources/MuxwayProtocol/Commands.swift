import Foundation

/// The command row under the key row: what the program in the focused pane is driven with, one
/// button each. Claude Code, Codex and Antigravity take their slash commands; a shell takes the
/// commands a person starts things with, then the lines sent to a shell lately. A command goes at once, followed by Enter,
/// or fills the text line and waits for the rest.
public enum Commands {
    public enum Kind: Sendable { case claude, codex, antigravity, shell }

    /// A command's tone tints its button: danger throws work away, start begins something, info only tells, act is the rest.
    public enum Tone: Sendable { case danger, start, info, act }

    /// `agent` is the AI CLI a shell starter launches, for its mark on the button.
    public struct Command: Equatable, Hashable, Sendable {
        public var label: String
        public var text: String
        public var send: Bool
        public var tone: Tone
        public var agent: Lens.Agent?
        public init(label: String, text: String, send: Bool, tone: Tone = .act, agent: Lens.Agent? = nil) {
            self.label = label; self.text = text; self.send = send; self.tone = tone; self.agent = agent
        }
    }

    private static func at(_ text: String, _ tone: Tone = .act) -> Command { Command(label: text, text: text, send: true, tone: tone) }
    private static func fill(_ text: String, _ tone: Tone = .act) -> Command { Command(label: text, text: "\(text) ", send: false, tone: tone) }
    private static func starts(_ text: String, _ agent: Lens.Agent) -> Command { Command(label: text, text: text, send: true, tone: .start, agent: agent) }

    public static let claude: [Command] = [
        at("/clear", .danger), at("/exit", .danger), at("/compact"), fill("/rename"), at("/model", .info), at("/resume", .start),
        at("/usage", .info), at("/context", .info), at("/help", .info), at("/status", .info), at("/cost", .info),
        at("/todos", .info), at("/plan", .start), at("/review"), at("/memory", .info), at("/init", .start), at("/config", .info),
        at("/permissions", .info), at("/mcp", .info), at("/agents", .info), at("/hooks", .info), at("/doctor", .info),
        at("/fast"), at("/export"),
    ]

    /// Codex CLI's slash commands.
    public static let codex: [Command] = [
        at("/new", .danger), at("/quit", .danger), at("/compact"), at("/model", .info), at("/approvals", .info), at("/status", .info),
        at("/diff", .info), at("/review"), at("/init", .start), at("/mcp", .info), fill("/mention"),
    ]

    /// Antigravity CLI's slash commands, from its reference.
    public static let antigravity: [Command] = [
        at("/clear", .danger), at("/exit", .danger), at("/rewind", .danger), at("/resume", .start), fill("/plan", .start),
        fill("/goal", .start), fill("/grill-me", .start), at("/diff", .info), at("/context", .info), at("/usage", .info),
        at("/model", .info), fill("/effort"), fill("/rename"), fill("/learn"), at("/tasks", .info), at("/agents", .info),
        at("/skills", .info), at("/permissions", .info), at("/hooks", .info), at("/mcp", .info), at("/config", .info), at("/help", .info),
    ]

    public static let shell: [Command] = [
        at("exit", .danger), at("htop", .info), starts("claude", .claude), starts("claude -c", .claude), starts("claude --resume", .claude),
        starts("codex", .codex), starts("agy", .antigravity), starts("gemini", .gemini), at("git status", .info), at("git diff", .info), at("git log --oneline -20", .info),
        at("git pull"), at("git push"), at("git stash"), at("git stash pop"), at("make"), at("make test"), at("npm test"), at("npm run build"),
        at("docker ps", .info), at("tmux ls", .info), at("ls", .info), at("ls -la", .info), at("pwd", .info), at("cd .."),
        at("clear"), at("history", .info), at("df -h", .info), at("free -h", .info),
    ]

    private static let shells: Set<String> = ["bash", "zsh", "fish", "sh", "dash", "ash", "ksh", "tcsh", "csh"]

    /// How many recent lines are kept, and how long a line may be to count as a command.
    /// The command row shows this many sent lines; the store keeps `storeMax`, for the ghost word.
    public static let recentMax = 8
    public static let storeMax = 200
    public static let lineMax = 200
    private static let labelMax = 24

    public static func isShell(_ command: String) -> Bool { shells.contains(command) }

    /// The row for `p`, or nil when its program has none. `recent` follows the fixed shell commands.
    public static func forPane(_ p: Pane, recent: [String]) -> (kind: Kind, commands: [Command])? {
        if Lens.isClaude(p) { return (.claude, claude) }
        let agent = Lens.agent(p)
        if agent == .codex { return (.codex, codex) }
        if agent == .antigravity { return (.antigravity, antigravity) }
        if isShell(p.command) {
            let fixed = Set(shell.map { $0.text })
            let more = recent.filter { !fixed.contains($0) }.prefix(recentMax).map { line -> Command in
                let s = line.unicodeScalars
                let label = s.count > labelMax ? String(String.UnicodeScalarView(s.prefix(labelMax - 1))) + "…" : line
                return Command(label: label, text: line, send: true)
            }
            return (.shell, shell + more)
        }
        return nil
    }

    private static let secretWords = Rx("authorization|token|passw(or)?d|secret|mxt_|api[_-]?key", ignoreCase: true)
    private static let assignment = Rx("(^|\\s)(export\\s+)?[A-Z][A-Z0-9_]*=")
    private static let clientP = Rx("(^|\\s)(mysql|mariadb|psql|mongo(sh)?|redis-cli|sshpass|smbclient|ftp)\\s(.*\\s)?-p\\S*")
    private static let userPass = Rx("\\s-[ua]\\s*\\S+:\\S+")

    /// A line that may carry a credential: a known word, a token prefix, an upper-case NAME=value, a database client's -p, a user:password.
    public static func looksSecret(_ line: String) -> Bool {
        secretWords.contains(line) || assignment.contains(line) || clientP.contains(line) || userPass.contains(line)
    }

    /// `recent` with `line` first, once; unchanged when the line is empty, too long or looks like a secret.
    public static func remembered(_ recent: [String], line: String) -> [String] {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty || t.utf16.count > lineMax || looksSecret(t) { return recent }
        return Array(([t] + recent.filter { $0 != t }).prefix(storeMax))
    }
}
