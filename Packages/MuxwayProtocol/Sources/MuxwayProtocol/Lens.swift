import Foundation

/// The lens: recognises a pane running an AI coding agent and says whether it is working or
/// waiting for its owner. Waiting comes from the pane's notification in the listing. Working
/// comes from the last event the hub sent for the pane (`working` is what the agent's hooks, or
/// the host's watcher, report) or, for a pane the app is reading, from its content changing.
/// The listing's `activity` is the window's, shared by every pane in it, so it is not used.
/// Later is the owner's own mark on the pane, kept by the host, and wins over the rest.
/// Done is the one quiet mark: a named harness that neither waits nor works and whose listing
/// carries `done_at`, its turn ended and not set to work again. It calls for nothing.
public enum Lens {
    public enum Status: Sendable { case waiting, working, done, quiet, later }

    /// The AI CLIs every client names, the browser's table.
    public enum Agent: String, Sendable, CaseIterable {
        case claude, codex, gemini, antigravity, opencode, copilot, aider, goose, amp, cursor

        public var label: String {
            switch self {
            case .claude: return "Claude"
            case .codex: return "Codex"
            case .gemini: return "Gemini"
            case .antigravity: return "Antigravity"
            case .opencode: return "OpenCode"
            case .copilot: return "Copilot"
            case .aider: return "aider"
            case .goose: return "goose"
            case .amp: return "Amp"
            case .cursor: return "Cursor"
            }
        }
    }

    /// How recent a content change must be to count as working.
    public static let recentSeconds: Int64 = 10

    /// How long after this client's own input or resize a change of content is its own doing.
    public static let ownSeconds: Int64 = 3

    /// Claude Code's mark, and the sparks it leads its title with before what it is on.
    public static let mark = "✳"
    private static let sparks = Rx("^[✳✶✻✽✢]\\s*")

    private static let commands: [String: Agent] = [
        "claude": .claude, "codex": .codex, "gemini": .gemini, "agy": .antigravity,
        "opencode": .opencode, "copilot": .copilot, "aider": .aider, "goose": .goose,
        "amp": .amp, "cursor-agent": .cursor,
    ]

    /// The ones that run under an interpreter, by their name in the title.
    private static let inTitle: [(Agent, Rx)] = [
        (.gemini, Rx("\\bgemini\\b", ignoreCase: true)),
        (.antigravity, Rx("\\bantigravity\\b", ignoreCase: true)),
        (.copilot, Rx("\\bcopilot\\b", ignoreCase: true)),
    ]
    private static let interpreters: Set<String> = ["node", "bun", "deno", "python", "python3", "uv"]

    /// The agent in the pane, by its command, Claude's spark, or its name in the title under an interpreter.
    /// A known shell is never one: a title outlives the program that wrote it, and a shell Claude
    /// has left still carries Claude's spark (muxway#518).
    public static func agent(_ p: Pane) -> Agent? {
        if Commands.isShell(p.command) { return nil }
        if p.command == "claude" || sparks.contains(p.title) { return .claude }
        if let a = commands[p.command] { return a }
        if interpreters.contains(p.command) {
            for (a, re) in inTitle where re.contains(p.title) { return a }
        }
        return nil
    }

    public static func isClaude(_ p: Pane) -> Bool { agent(p) == .claude }

    /// What a pane is, for a person: the program, and what it says about itself.
    public struct Description: Equatable, Sendable {
        public var agent: Agent?
        public var name: String
        public var status: String
        public init(agent: Agent?, name: String, status: String) { self.agent = agent; self.name = name; self.status = status }
        public var claude: Bool { agent == .claude }
    }

    /// An agent is named, with the status it writes into the title (Claude's "codename") after;
    /// anything else is its command, with the title when that adds something. A pane its owner
    /// named goes by the alias, and what the program says about itself becomes the status.
    public static func describe(_ p: Pane) -> Description {
        if !p.alias.isEmpty {
            var bare = p
            bare.alias = ""
            let d = describe(bare)
            return Description(agent: d.agent, name: p.alias, status: d.agent != nil ? d.status : said(d))
        }
        let title = p.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let agent = agent(p)
        if agent == .claude {
            let status = sparks.replace(title, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Description(agent: agent, name: Agent.claude.label, status: status == p.command ? "" : status)
        }
        if let agent {
            let status = title == p.command || title.lowercased() == agent.label.lowercased() ? "" : title
            return Description(agent: agent, name: agent.label, status: status)
        }
        let name = p.command.isEmpty ? p.label : p.command
        return Description(agent: nil, name: name, status: title == p.command ? "" : title)
    }

    /// Whether a change of content seen at `at` says the program is working: the first read of a
    /// pane fills the screen and a change just after this client typed or resized is its own.
    public static func changeCounts(firstRead: Bool, ownAt: Int64, at: Int64) -> Bool { !firstRead && at - ownAt >= ownSeconds }

    /// `changed`: the screen moved in the last `recentSeconds`. An idle notice while it still
    /// moves is the program's own background work, not a pane waiting for its owner.
    public static func status(_ p: Pane, lastKind: String?, changed: Bool) -> Status {
        let agent = agent(p) != nil
        if p.later { return .later }
        if let a = p.attention, !(a.kind == "idle" && agent && changed) { return .waiting }
        if agent && (lastKind == "working" || changed) { return .working }
        if agent && p.doneAt > 0 { return .done }
        return .quiet
    }

    /// One character for tabs and headers; nil when there is nothing to say.
    public static func glyph(_ status: Status, _ kind: String?) -> String? {
        switch status {
        case .waiting:
            switch kind {
            case "permission": return "!"
            case "question": return "?"
            case "idle": return "z"
            case "done": return "✓"
            default: return "!"
            }
        case .working: return "⟳"
        case .done: return "✓"
        case .quiet: return nil
        case .later: return "☾"
        }
    }

    /// The word next to the glyph.
    public static func word(_ status: Status, _ kind: String?) -> String? {
        switch status {
        case .waiting: return kind ?? "waiting"
        case .working: return "working"
        case .done: return "done"
        case .quiet: return nil
        case .later: return "later"
        }
    }

    private static func said(_ d: Description) -> String { d.status.isEmpty ? d.name : "\(d.name) · \(d.status)" }

    /// The name with the status after it: `Claude · fixing the build`, `vim · notes.md`, `review · fixing the build`.
    public static func name(_ p: Pane) -> String { said(describe(p)) }

    /// A tab's name: the alias; else an agent's status alone (Claude's codename); else the name.
    public static func tab(_ p: Pane) -> String {
        if !p.alias.isEmpty { return p.alias }
        let d = describe(p)
        if d.agent != nil { return d.status.isEmpty ? d.name : d.status }
        return name(p)
    }

    /// An alias as the hub takes it; empty takes the name away.
    public static let alias = Rx("^[a-z0-9-]{0,32}$")
    private static let aliasBlanks = Rx("[\\s_]+")
    private static let aliasOther = Rx("[^a-z0-9-]")

    /// What a typed name becomes: lower case, a space or `_` to `-`, the rest dropped, 32 at most.
    public static func aliasOf(_ typed: String) -> String {
        String(aliasOther.replace(aliasBlanks.replace(typed.lowercased(), with: "-"), with: "").prefix(32))
    }

    /// The last segment of the directory the pane works in, for the header; nil when the host gave none.
    public static func folder(_ p: Pane) -> String? {
        guard var cwd = p.cwd else { return nil }
        while cwd.hasSuffix("/") { cwd.removeLast() }
        let last = cwd.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        return last.isEmpty ? "/" : last
    }
}
