import Foundation

/// `sessions`: the host's agent lets clients start sessions; `close`: and close writable panes;
/// `preview`: it serves files under roots its owner named, to writers, when a pane prints their paths;
/// `dir`: and lists a shell pane's directory under them, so its names on the screen are links;
/// `rename`: and names panes for a writer; `later`: and parks panes for later; `mail`: and holds
/// mail for its panes' processes; `move`: a fit never moves panes on it, so a sized layout that
/// means to move them says so; `brief`: a text may carry the wish for a brief answer.
public struct Host: Equatable, Hashable, Sendable {
    public var name: String
    public var online: Bool
    public var sessions: Bool
    public var close: Bool
    public var keys: Int
    public var preview: Bool
    public var hub: String
    public var ask: Bool
    public var dir: Bool
    public var rename: Bool
    public var later: Bool
    public var mail: Bool
    public var move: Bool
    public var brief: Bool

    public init(name: String, online: Bool, sessions: Bool = false, close: Bool = false, keys: Int = 0, preview: Bool = false,
                hub: String = "", ask: Bool = false, dir: Bool = false, rename: Bool = false, later: Bool = false,
                mail: Bool = false, move: Bool = false, brief: Bool = false) {
        self.name = name; self.online = online; self.sessions = sessions; self.close = close; self.keys = keys
        self.preview = preview; self.hub = hub; self.ask = ask; self.dir = dir; self.rename = rename
        self.later = later; self.mail = mail; self.move = move; self.brief = brief
    }
}

/// A pane this one wrote or mailed to, or was written to by, in the last ten minutes; `way` is `to`, `from` or `both`.
public struct Talk: Equatable, Hashable, Sendable {
    public var address: String
    public var paneId: String
    public var at: Int64
    public var way: String
    public init(address: String, paneId: String, at: Int64, way: String) {
        self.address = address; self.paneId = paneId; self.at = at; self.way = way
    }
}

/// Unread mail held for the pane's process: how much, and when the newest came.
public struct Mail: Equatable, Hashable, Sendable {
    public var unread: Int
    public var at: Int64
    public init(unread: Int, at: Int64) { self.unread = unread; self.at = at }
}

/// One end of a write or a mail: the pane as it was addressed then, with the id to follow when it moves.
public struct End: Equatable, Hashable, Sendable {
    public var host: String
    public var address: String
    public var paneId: String
    public var alias: String
    public init(host: String, address: String, paneId: String, alias: String = "") {
        self.host = host; self.address = address; self.paneId = paneId; self.alias = alias
    }
}

/// One mail of a pane's mailbox, as `GET /v1/panes/{address}/mail` lists it. `from` is nil for a
/// client that is not a pane, and for an origin the token may not read; `readAt` is 0 until the
/// process read it; `replyTo` names the mail this one answers, `replied` says the pane answered it.
public struct Letter: Equatable, Hashable, Sendable {
    public var id: Int64
    public var at: Int64
    public var actor: String
    public var from: End?
    public var text: String
    public var readAt: Int64
    public var replyTo: Int64
    public var replied: Bool
    public init(id: Int64, at: Int64, actor: String, from: End?, text: String, readAt: Int64 = 0, replyTo: Int64 = 0, replied: Bool = false) {
        self.id = id; self.at = at; self.actor = actor; self.from = from; self.text = text
        self.readAt = readAt; self.replyTo = replyTo; self.replied = replied
    }
    public var unread: Bool { readAt == 0 }
}

/// One entry of the talk feed, `GET /v1/talk`: a write that named its origin, or a mail, from one
/// pane to another. `text` is the first 200 characters, `bytes` the whole length; `from` is nil
/// for a mail from a client that is not a pane; `hub` is the app's id for the hub that listed it.
public struct TalkEntry: Equatable, Hashable, Sendable {
    public var seq: Int64
    public var at: Int64
    public var actor: String
    public var from: End?
    public var to: End
    public var kind: String
    public var bytes: Int
    public var text: String
    public var id: Int64
    public var replyTo: Int64
    public var hub: String
    public init(seq: Int64, at: Int64, actor: String, from: End?, to: End, kind: String, bytes: Int, text: String,
                id: Int64 = 0, replyTo: Int64 = 0, hub: String = "") {
        self.seq = seq; self.at = at; self.actor = actor; self.from = from; self.to = to; self.kind = kind
        self.bytes = bytes; self.text = text; self.id = id; self.replyTo = replyTo; self.hub = hub
    }
}

/// `choices`: the fixed answers of a question asked with `muxway ask`, empty for any other notification.
public struct Attention: Equatable, Hashable, Sendable {
    public var kind: String
    public var at: Int64
    public var text: String
    public var choices: [String]
    public init(kind: String, at: Int64, text: String, choices: [String] = []) {
        self.kind = kind; self.at = at; self.text = text; self.choices = choices
    }
}

/// Who holds a window's size: the fitting principal's name as the hub names tokens, the label its
/// client gave itself (may be empty), when the fit landed, and whether this token sent it.
public struct SizedBy: Equatable, Hashable, Sendable {
    public var token: String
    public var client: String
    public var at: Int64
    public var mine: Bool
    public init(token: String, client: String, at: Int64, mine: Bool) {
        self.token = token; self.client = client; self.at = at; self.mine = mine
    }
}

public struct Pane: Equatable, Hashable, Sendable, Identifiable {
    public var host: String
    public var address: String
    public var session: String
    public var windowIndex: Int
    public var window: String
    public var paneIndex: Int
    public var paneId: String
    public var width: Int
    public var height: Int
    public var title: String
    public var command: String
    public var mode: String
    public var alias: String
    public var activity: Int64
    public var attention: Attention?
    /// Whether the program asked its terminal for the mouse; nil when the hub does not say.
    public var mouse: Bool?
    /// The cursor's cell, 1-based, where the program waits for input; 0 when the hub does not say.
    public var cursorX: Int
    public var cursorY: Int
    /// The app's id for the hub that listed the pane; "" before the app set it.
    public var hub: String
    /// tmux's layout string for the pane's window, as the listing carries it; "" from an older hub.
    public var windowLayout: String
    /// The panes this one talked with lately, as the hub lists them; empty when it did not.
    public var talk: [Talk]
    /// Unread mail for the pane's process; nil while there is none.
    public var mail: Mail?
    /// The pane's directory under a preview root, for a writer; nil otherwise. The header shows its last segment.
    public var cwd: String?
    /// Whether the owner parked the pane for later, and when; the attention stays underneath.
    public var later: Bool
    public var laterAt: Int64
    /// How many live read-only shares this token made of the pane; 0 for everyone else.
    public var shared: Int
    /// The only pane of its session, exposed or not: closing it ends the session.
    public var last: Bool
    /// The last muxway fit that sized the pane's window, while one holds it; nil when nobody does, or from an older hub.
    public var sizedBy: SizedBy?
    /// When the pane's harness last ended a turn, by the host's clock, until it works again; 0 when the listing carries none.
    public var doneAt: Int64

    public init(host: String, address: String, session: String, windowIndex: Int, window: String, paneIndex: Int, paneId: String,
                width: Int, height: Int, title: String, command: String, mode: String, alias: String, activity: Int64,
                attention: Attention?, mouse: Bool? = nil, cursorX: Int = 0, cursorY: Int = 0, hub: String = "",
                windowLayout: String = "", talk: [Talk] = [], mail: Mail? = nil, cwd: String? = nil, later: Bool = false,
                laterAt: Int64 = 0, shared: Int = 0, last: Bool = false, sizedBy: SizedBy? = nil, doneAt: Int64 = 0) {
        self.host = host; self.address = address; self.session = session; self.windowIndex = windowIndex
        self.window = window; self.paneIndex = paneIndex; self.paneId = paneId; self.width = width; self.height = height
        self.title = title; self.command = command; self.mode = mode; self.alias = alias; self.activity = activity
        self.attention = attention; self.mouse = mouse; self.cursorX = cursorX; self.cursorY = cursorY; self.hub = hub
        self.windowLayout = windowLayout; self.talk = talk; self.mail = mail; self.cwd = cwd; self.later = later
        self.laterAt = laterAt; self.shared = shared; self.last = last; self.sizedBy = sizedBy; self.doneAt = doneAt
    }

    public var writable: Bool { mode == "write" }

    /// What the app knows the pane by: the hub and the address (see `Keys`).
    public var key: String { Keys.make(hub, address) }
    public var id: String { key }

    /// The alias when there is one, else session/window.pane.
    public var label: String { alias.isEmpty ? "\(session)/\(windowIndex).\(paneIndex)" : alias }

    /// The name with its status: the command and what the program says of itself, or Claude and its codename.
    public var name: String { Lens.name(self) }

    /// A tab's name: Claude's codename alone, else `name`.
    public var tab: String { Lens.tab(self) }

    /// The tmux address, `host/session/window.pane`, second to the name.
    public var place: String { "\(host)/\(session)/\(windowIndex).\(paneIndex)" }
}

/// A resize's answer: the pane as listed, and every pane of its window when the host took the
/// layout. `layoutDropped`: the fit's layout had another shape than the window and did not say
/// move, so the host took the size alone and moved nothing. `held`: the host's own word that it
/// could not give the size asked; false where it gave it, and from an agent that never says.
public struct Resized: Equatable, Sendable {
    public var pane: Pane
    public var panes: [Pane]
    public var layoutDropped: Bool
    public var held: Bool
    public init(pane: Pane, panes: [Pane] = [], layoutDropped: Bool = false, held: Bool = false) {
        self.pane = pane; self.panes = panes; self.layoutDropped = layoutDropped; self.held = held
    }
}

/// `trimmed`: blank rows at the bottom of the screen the host left out of `content`.
public struct PaneRead: Equatable, Sendable {
    public var pane: Pane
    public var content: String
    public var etag: String
    public var trimmed: Int
    public init(pane: Pane, content: String, etag: String, trimmed: Int = 0) {
        self.pane = pane; self.content = content; self.etag = etag; self.trimmed = trimmed
    }
    /// How many of `content`'s last rows are the screen: the pane's rows less the blank ones left out.
    public var screenRows: Int { max(pane.height - trimmed, 0) }
}

public struct Event: Equatable, Hashable, Sendable {
    public var seq: Int64
    public var at: Int64
    public var host: String
    public var address: String
    public var paneId: String
    public var alias: String
    public var kind: String
    public var text: String
    public var choices: [String]
    public init(seq: Int64, at: Int64, host: String, address: String, paneId: String, alias: String, kind: String, text: String, choices: [String] = []) {
        self.seq = seq; self.at = at; self.host = host; self.address = address; self.paneId = paneId
        self.alias = alias; self.kind = kind; self.text = text; self.choices = choices
    }
}

public struct Events: Equatable, Sendable {
    public var events: [Event]
    public var next: Int64
    public init(events: [Event], next: Int64) { self.events = events; self.next = next }
}

/// One line of the hub's log, for an admin.
public struct LogLine: Equatable, Hashable, Sendable {
    public var seq: Int64
    public var at: Int64
    public var level: String
    public var msg: String
    public var attrs: [String: String]
    public init(seq: Int64, at: Int64, level: String, msg: String, attrs: [String: String]) {
        self.seq = seq; self.at = at; self.level = level; self.msg = msg; self.attrs = attrs
    }
    public var warning: Bool { level != "INFO" }
}

/// Someone connected to the hub: a browser session, which `id` names for ending it, or a
/// bearer client. `who` is the token's name or the user's address.
public struct AdminClient: Equatable, Hashable, Sendable {
    public var kind: String
    public var id: String
    public var client: String
    public var who: String
    public var addr: String
    public var since: Int64
    public var seen: Int64
    public init(kind: String, id: String, client: String, who: String, addr: String, since: Int64, seen: Int64) {
        self.kind = kind; self.id = id; self.client = client; self.who = who; self.addr = addr; self.since = since; self.seen = seen
    }
    public var endable: Bool { kind == "session" && !id.isEmpty }
}

/// The hub said no, or did not answer. `code` is the protocol's error code.
public struct ApiError: Error, Equatable, Sendable, CustomStringConvertible {
    public let status: Int
    public let code: String
    public init(status: Int, code: String) { self.status = status; self.code = code }

    public var message: String { ApiError.messageFor(status, code) }
    public var description: String { message }

    public static func messageFor(_ status: Int, _ code: String) -> String {
        switch code {
        case "unauthorized": return "Token refused"
        case "read_only": return "Read only"
        case "forbidden": return "Not allowed"
        case "not_found": return "Not found"
        case "too_large": return "Too long"
        case "locked_out": return "Too many failed logins from this network. Wait ten minutes"
        case "rate_limited": return "Too many requests, slow down"
        case "host_offline": return "Host offline"
        case "exists": return "That name is taken"
        case "alias_taken": return "Another pane on the host has that name"
        case "bad_alias": return "A name is a-z, 0-9 and -, up to 32"
        case "too_many": return "Too many already: 8 panes a window, 32 sessions"
        case "provider_unavailable": return "Transcriber unavailable"
        case "unsupported": return "Not a type the host takes"
        case "inbox_full": return "The host's inbox is full"
        case "no_question": return "Nothing waits there any more"
        case "bad_json", "bad_input", "bad_parameter": return "The hub refused the request"
        case "no_mouse_hub": return "This hub has no mouse support yet"
        case "no_mouse_pane": return "No mouse in this pane"
        case "offline": return "No connection"
        case "keychain": return "The Keychain did not open the token, try again"
        case "bad_answer": return "The hub's answer made no sense"
        default: return status > 0 ? "Unexpected answer \(status)" : "No connection"
        }
    }
}
