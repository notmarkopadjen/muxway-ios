import Foundation
import MuxwayProtocol
import Observation

/// A host as a hub lists it. Foundation has a `Host` of its own, so the model names this one.
public typealias HubHost = MuxwayProtocol.Host

/// What the app shows of one open pane: its last frame, and what it knows of its size.
@MainActor @Observable
public final class PaneState: Identifiable {
    public let key: String
    public nonisolated var id: String { key }
    public var address: String { Keys.address(key) }

    public var pane: Pane?
    /// The pane's text as the hub sent it, colour sequences kept and every other escape dropped.
    public var content = ""
    /// Blank rows at the bottom of the screen the host left out of `content`.
    public var trimmed = 0
    public var error: String?
    /// The clock at the last frame, `HH:mm:ss`.
    public var updated = ""
    public var busy = false
    /// When the content last changed by the program's own doing, in seconds.
    public var changedAt: Int64 = 0
    /// Whether a frame was ever read: the first one fills the screen and says nothing of work.
    public var read = false
    /// Whether this client's fit landed, and whether the host said it could not give the size.
    public var fitted = false
    public var fitHeld = false
    /// The size last asked for, `80x24` and what went with it.
    public var fitKey = ""

    @ObservationIgnored var etag: String?
    @ObservationIgnored var ownAt: Int64 = 0
    /// The pane's id, once a frame gave it: the tile follows the pane by it.
    @ObservationIgnored var paneId = ""
    @ObservationIgnored var missing = false
    @ObservationIgnored var fitAt: Int64 = 0
    @ObservationIgnored var fitRetried = false
    /// Direct typing's presses not sent yet, oldest first (`AppModel.direct`).
    @ObservationIgnored var queued: [Typed] = []
    @ObservationIgnored var fitTask: Task<Void, Never>?
    /// The cells the tile last measured for itself, for a window fitted as one.
    @ObservationIgnored var want: WindowLayout.Size?
    @ObservationIgnored var lastRefit: Int64 = 0
    /// Wheel notches behind the request in flight, and the task draining them (`AppModel.wheel`).
    @ObservationIgnored let wheel = WheelQueue()
    @ObservationIgnored var wheelTask: Task<Void, Never>?

    init(key: String) { self.key = key }

    /// A tile's state carried to the pane's new address.
    func take(_ o: PaneState) {
        pane = o.pane; content = o.content; trimmed = o.trimmed; error = o.error; updated = o.updated
        changedAt = o.changedAt; read = o.read; fitted = o.fitted; fitHeld = o.fitHeld; fitKey = o.fitKey
        etag = nil; ownAt = o.ownAt; paneId = o.paneId; fitAt = o.fitAt; fitRetried = o.fitRetried; want = o.want
    }
}

/// One hub in use: what it listed, and what it said of itself.
@MainActor @Observable
public final class Conn: Identifiable {
    public let hub: Hub
    public nonisolated var id: String { hub.id }
    public var name: String { hub.name }

    public var hosts: [HubHost] = []
    public var panes: [Pane] = []
    public var listError: String?
    public var listing = false
    /// Whether the hub answered a listing at least once.
    public var listed = false
    public var talk: [TalkEntry] = []
    public var admin = false
    public var transcriber = false
    /// Whether the hub shares panes; nil until it answered either way.
    public var sharing: Bool?
    public var shares: [Share] = []
    public var desk: Desk?
    /// Whether the hub was asked for its desk and answered (a `404` is an answer: no desks).
    public var deskAsked = false
    public var colours: ColourMap?
    public var log: [LogLine] = []
    public var clients: [AdminClient] = []
    public var adminError: String?

    @ObservationIgnored let api: Api
    @ObservationIgnored var cursor: Int64?
    @ObservationIgnored var deskEtag: String?
    @ObservationIgnored var coloursEtag: String?
    @ObservationIgnored var noColours = false
    @ObservationIgnored var probed = false
    @ObservationIgnored var followTask: Task<Void, Never>?
    @ObservationIgnored var listTask: Task<Void, Never>?
    @ObservationIgnored var lastListAt: Int64 = 0
    @ObservationIgnored var deskReadOnly = false
    /// Whether the hub takes a wheel `count`; one from before the field says no once, and
    /// from then on the notches go one at a time.
    @ObservationIgnored var wheelCounts = true

    init(hub: Hub, api: Api) { self.hub = hub; self.api = api }
}

/// The pane view: which panes are tiles, which one has the focus, and how they share the screen.
public struct ViewState: Equatable, Sendable {
    /// The tiles' pane keys, in tile order; four at most.
    public var tiles: [String] = []
    public var focused = ""
    public var arrangement = Arrangement.row
    /// The tree when it was made by hand (`arrangement == .custom`).
    public var custom: WindowLayout.Node?
    public var weights: [String: [Double]] = [:]
    /// The tiles a zoom came from, while one pane is shown alone.
    public var unzoomed: [String]?

    public init() {}

    public var tree: WindowLayout.Node {
        if arrangement == .custom, let custom, Desks.validTree(custom, n: tiles.count) { return custom }
        return (arrangement == .custom ? Arrangement.row : arrangement).tree(tiles.count)
    }

    public var focusIndex: Int { tiles.firstIndex(of: focused) ?? 0 }
}

public enum SheetTarget: Identifiable, Equatable, Sendable {
    case mail(String), name(String), share(String)
    public var id: String {
        switch self {
        case .mail(let k): return "mail \(k)"
        case .name(let k): return "name \(k)"
        case .share(let k): return "share \(k)"
        }
    }
}

public enum AppSection: String, Hashable, CaseIterable, Sendable { case panes, inbox, mail, settings }

/// The app's one model: the hubs, what each listed, the pane view, and every call to a hub.
/// It imports nothing of Apple's but Foundation and Observation, so it is built and tested on
/// Linux against a real hub; the app draws it and hands it the Keychain and the preferences.
@MainActor @Observable
public final class AppModel {
    // MARK: what the views read

    public private(set) var settings: Settings
    public private(set) var conns: [Conn] = []
    public var section: AppSection = .panes
    public internal(set) var view = ViewState() {
        // A choice of full screen lasts while the view stays one tile, or stays a split: going
        // from one to several tiles or back, or leaving the view, hands it back to the rule.
        didSet { if Self.split(oldValue) != Self.split(view) || view.tiles.isEmpty { fullChoice = nil } }
    }
    /// The owner's own choice of full screen (`toggleFullScreen`), while it lasts; nil: the rule's.
    public internal(set) var fullChoice: Bool?
    /// Whether the pane view is in front (in compact width; in regular width it is beside the list).
    public var viewOpen = false
    public internal(set) var states: [String: PaneState] = [:]
    /// The last event's kind per pane, as the hub sent it.
    public internal(set) var lastKind: [String: String] = [:]
    /// The pane each of those events named, by its id: the kind follows the pane, not its address.
    @ObservationIgnored var kindId: [String: String] = [:]
    /// Rows picked in the list for *open side by side*.
    public internal(set) var picked: [String] = []
    /// A line for the owner: a refused token, a refusal in words. Shown until dismissed.
    public var notice: String?
    public var sendError: String?
    /// The last lines sent to a shell, newest first.
    public internal(set) var recent: [String]
    /// A scanned or opened connect code for a hub that already has a token: asked before it is replaced.
    public internal(set) var pendingCode: (code: Setup.Code, hub: Hub)?
    public internal(set) var talkSeen: [String: Int64]
    public internal(set) var mailboxes: [String: [Letter]] = [:]
    public internal(set) var mailboxErrors: [String: String] = [:]
    /// Counts up every second while the model runs, so that ages and the working mark are redrawn.
    public private(set) var tick: Int64 = 0

    /// The input line, kept here so that folding and unfolding the device loses nothing of it.
    public var line = ""
    /// While a file goes to a pane's inbox: `⇪ shot.png · 2.1 KiB…`, for the line to show.
    public var fileGoing: String?
    /// A clip is with the hub's transcriber: the line's place says so until the words are back.
    public var hearing = false
    @ObservationIgnored var lastClipAt: Int64 = -Clip.everyMs
    /// The sheet over the pane view, and the pane it is for.
    public var sheet: SheetTarget?

    public let clientLabel: String

    // MARK: what it is given

    @ObservationIgnored let tokens: TokenStore
    @ObservationIgnored let store: SettingsStore
    @ObservationIgnored let debug: Bool
    @ObservationIgnored let userAgent: String
    @ObservationIgnored let transport: Transport?
    @ObservationIgnored let clock: () -> Date
    /// Called after every listing with the panes that wait, for notifications and the watch.
    @ObservationIgnored public var onListed: (() -> Void)?

    @ObservationIgnored var running = false {
        didSet { if following != running { following = running } }
    }
    /// Whether the hubs are followed now: from `start` to `stop`. For the UI tests' debug element.
    public private(set) var following = false
    @ObservationIgnored var pollTask: Task<Void, Never>?
    @ObservationIgnored var tickTask: Task<Void, Never>?
    @ObservationIgnored var deskTask: Task<Void, Never>?
    @ObservationIgnored var pendingOpen: String?
    @ObservationIgnored var usedAt: Int64 = 0
    @ObservationIgnored var deskBaseline: Desk?
    @ObservationIgnored var focusedAt: [String: Int64] = [:]
    /// The gate every request of the watch passes; made when the watch first asks.
    @ObservationIgnored var gate: WatchGate?
    /// The limit on answers given by voice (`voiceRefusal`).
    @ObservationIgnored var voiceLimit = WriteLimit()

    /// - Parameters:
    ///   - debug: a debug build, which may reach a hub on this device's loopback in the clear.
    ///   - model: the device's model, for the label other clients show (`held by phone · iPhone Duo`).
    ///   - transport: every hub's transport; nil for the real one. A fixture or a recorder in tests.
    public init(tokens: TokenStore, store: KeyValueStore, debug: Bool, model: String, userAgent: String,
                transport: Transport? = nil, clock: @escaping () -> Date = Date.init) {
        self.tokens = tokens
        self.store = SettingsStore(store, debug: debug)
        self.debug = debug
        self.clientLabel = Label.of(model)
        self.userAgent = userAgent
        self.transport = transport
        self.clock = clock
        self.settings = self.store.load()
        self.recent = self.store.recent()
        self.talkSeen = self.store.talkSeen()
        rebuildConns()
    }

    // MARK: time

    var nowSeconds: Int64 { Int64(clock().timeIntervalSince1970) }
    var nowMs: Int64 { Int64(clock().timeIntervalSince1970 * 1000) }

    // MARK: derived

    public var hosts: [HubHost] { conns.flatMap(\.hosts) }
    public var panes: [Pane] { conns.flatMap(\.panes) }
    public var hasToken: Bool { !conns.isEmpty }
    public var listing: Bool { conns.contains { $0.listing } }
    public var waiting: [Pane] { Inbox.waiting(panes) }
    /// What waits and is not parked: the count on the inbox's cell.
    public var waitingCount: Int { waiting.filter { !$0.later }.count }
    public var talk: [TalkEntry] { Feed.merge(conns.map(\.talk)) }
    public var unseen: Int { Feed.unseen(talk, seen: talkSeen) }
    public var groups: [String: Int] { Groups.of(panes) }
    /// The parked panes: the minimised row and the list's *later* group.
    public var parked: [Pane] { panes.filter(\.later) }

    public func conn(_ hubId: String) -> Conn? { conns.first { $0.id == hubId } ?? (hubId.isEmpty ? conns.first : nil) }
    func conn(of key: String) -> Conn? { conn(Keys.hub(key)) }
    public func pane(_ key: String) -> Pane? { panes.first { $0.key == key } ?? states[key]?.pane }
    public func host(of key: String) -> HubHost? {
        guard let p = pane(key) else { return nil }
        return hosts.first { $0.hub == p.hub && $0.name == p.host }
    }
    public func hubName(_ id: String) -> String { settings.hubs.first { $0.id == id }?.name ?? "" }

    /// What the lens says about a pane right now.
    public func status(_ pane: Pane) -> Lens.Status {
        let now = nowSeconds
        let changed = states[pane.key].map { now - $0.changedAt >= 0 && now - $0.changedAt <= Lens.recentSeconds } ?? false
        return Lens.status(pane, lastKind: lastKind[pane.key], changed: changed)
    }

    /// The directory's colour for a pane: the name of one of the twelve, or nil.
    public func colour(of pane: Pane?) -> String? {
        guard let pane, let c = conn(pane.hub) else { return nil }
        return Colours.of(pane.cwd, pins: c.colours?.colours ?? [:])
    }

    public func state(_ key: String) -> PaneState {
        if let s = states[key] { return s }
        let s = PaneState(key: key)
        states[key] = s
        return s
    }

    public func ago(_ at: Int64) -> String { at > 0 ? Inbox.ago(at, now: nowSeconds) : "" }

    // MARK: settings and hubs

    public func saveSettings(_ s: Settings) {
        var kept = s
        kept.hubs = settings.hubs
        // Answering by voice is a part of reading by voice, never a state of its own.
        if !kept.siriRead { kept.siriAnswer = false }
        let outside = kept.theme != settings.theme || kept.siriRead != settings.siriRead || kept.notifyText != settings.notifyText
        settings = kept
        store.save(kept)
        // What is shown outside the app follows the theme, the text setting and what Siri may know.
        if outside { onListed?() }
    }

    public func hasToken(for id: String) -> Bool { tokens.has(hub: id) }

    private func makeApi(_ hub: Hub, _ token: String) -> Api {
        if let transport { return Api(baseUrl: hub.url, token: token, userAgent: userAgent, transport: transport) }
        return Api(baseUrl: hub.url, token: token, userAgent: userAgent)
    }

    /// One `Conn` per hub that has a token, kept across calls so a listing survives a rename.
    func rebuildConns() {
        var next: [Conn] = []
        for hub in settings.hubs {
            guard let token = tokens.token(hub: hub.id), !token.isEmpty else { continue }
            if let old = conns.first(where: { $0.hub == hub }) { next.append(old); continue }
            conns.first { $0.id == hub.id }?.followTask?.cancel()
            next.append(Conn(hub: hub, api: makeApi(hub, token)))
        }
        for gone in conns where !next.contains(where: { $0 === gone }) {
            gone.followTask?.cancel()
            gone.listTask?.cancel()
        }
        conns = next
        if running { for c in conns where c.followTask == nil { startFollowing(c) } }
    }

    /// Adds a hub, or changes one. An empty `token` keeps the one stored. Returns what is wrong, or nil.
    public func saveHub(id: String?, name: String, url: String, token: String) -> String? {
        let checked = HubUrl.check(url, debug: debug)
        guard let clean = checked.url else { return checked.why ?? "Not a URL" }
        var hubs = settings.hubs
        let others = hubs.filter { $0.id != id }
        if others.contains(where: { $0.url == clean }) { return "That hub is already listed" }
        let typed = name.trimmingCharacters(in: .whitespaces)
        let hubName = typed.isEmpty ? Hubs.defaultName(clean, taken: others) : typed
        if !Hubs.name.matches(hubName) { return "A name is a-z, 0-9 and -, up to 32" }
        if others.contains(where: { $0.name == hubName }) { return "That name is taken" }
        let secret = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if secret != Input.printable(secret) || secret.utf8.count > 512 { return "That is not a token" }
        let hubId: String
        if let id, let i = hubs.firstIndex(where: { $0.id == id }) {
            hubId = id
            if secret.isEmpty && !tokens.has(hub: id) { return "Paste or scan a token" }
            // A token goes with the hub it was made for: another address needs its own.
            if hubs[i].url != clean && secret.isEmpty { return "Another address needs its own token" }
            hubs[i] = Hub(id: id, name: hubName, url: clean)
        } else {
            if secret.isEmpty { return "Paste or scan a token" }
            if hubs.count >= Hubs.max { return "Too many hubs" }
            hubId = Hubs.newId(hubs)
            hubs.append(Hub(id: hubId, name: hubName, url: clean))
        }
        if !secret.isEmpty {
            do { try tokens.save(hub: hubId, token: secret) } catch { return ApiError.messageFor(0, "keychain") }
            // A new token is a new connection: nothing of the old one's cursor or listing is kept.
            if let old = conns.first(where: { $0.id == hubId }) {
                old.followTask?.cancel(); old.listTask?.cancel()
                conns.removeAll { $0 === old }
            }
        }
        settings.hubs = hubs
        store.save(settings)
        rebuildConns()
        if let c = conn(hubId) { refreshList(c) }
        return nil
    }

    public func removeHub(_ id: String) {
        tokens.delete(hub: id)
        dropHub(id)
        settings.hubs.removeAll { $0.id == id }
        store.save(settings)
        rebuildConns()
        // What is shown outside the app (notifications, the watch, the widget) loses the hub's panes now.
        onListed?()
    }

    /// Everything the app held of a hub goes with it: its tiles, their states, its marks.
    private func dropHub(_ id: String) {
        let gone = view.tiles.filter { Keys.hub($0) == id }
        for k in gone { closeTile(k, release: false) }
        for k in states.keys where Keys.hub(k) == id { states[k]?.fitTask?.cancel(); states[k] = nil }
        lastKind = lastKind.filter { Keys.hub($0.key) != id }
        kindId = kindId.filter { Keys.hub($0.key) != id }
        focusedAt = focusedAt.filter { Keys.hub($0.key) != id }
        picked.removeAll { Keys.hub($0) == id }
        talkSeen[id] = nil
        store.saveTalkSeen(talkSeen)
    }

    /// A 401 is final: the token is wrong, expired or revoked. It is deleted so nothing retries
    /// it, which would only run the hub's lockout up for this network. The other hubs go on.
    func tokenRefused(_ c: Conn) {
        guard conns.contains(where: { $0 === c }) else { return }
        tokens.delete(hub: c.id)
        c.followTask?.cancel()
        c.listTask?.cancel()
        dropHub(c.id)
        conns.removeAll { $0 === c }
        notice = "\(c.name) refused the stored token, so it was forgotten. Paste or scan a new one."
        if conns.isEmpty { section = .settings; viewOpen = false }
        onListed?()
    }

    // MARK: the connect code and links

    /// A connect code as scanned or opened: `muxway://connect?hub=…&token=…`. Returns what is wrong, or nil.
    public func connectWithCode(_ text: String) -> String? {
        guard let code = Setup.parse(text) else { return "That is not a muxway connect code" }
        let checked = HubUrl.check(code.hub, debug: debug)
        guard let url = checked.url else { return checked.why ?? "Not a URL" }
        if let known = settings.hubs.first(where: { $0.url == url }), tokens.has(hub: known.id) {
            // Never replaced without asking: any app or page can fire the link.
            pendingCode = (code, known)
            return nil
        }
        let known = settings.hubs.first { $0.url == url }
        return saveHub(id: known?.id, name: known?.name ?? "", url: url, token: code.token)
    }

    public func replaceWithCode() -> String? {
        guard let p = pendingCode else { return nil }
        pendingCode = nil
        return saveHub(id: p.hub.id, name: p.hub.name, url: p.hub.url, token: p.code.token)
    }

    public func keepToken() { pendingCode = nil }

    /// `muxway://open?pane=<key>`: a pane that fits the grammar and is listed is opened; anything
    /// else does nothing. `muxway://connect…` is a connect code.
    public func openLink(_ link: String) -> String? {
        guard let comps = URLComponents(string: link), comps.scheme == "muxway" else { return nil }
        if comps.host == "connect" { return connectWithCode(link) }
        guard comps.host == "open", comps.path.isEmpty || comps.path == "/",
              let items = comps.queryItems, items.count == 1, items[0].name == "pane",
              let key = items[0].value, Keys.valid(key) else { return nil }
        if panes.contains(where: { $0.key == key }) {
            openPane(key)
        } else if conns.contains(where: { !$0.listed }) {
            // Not listed yet: opened by the first listing that has it, dropped by one that does not.
            pendingOpen = key
        }
        return nil
    }

    func openPending() {
        guard let key = pendingOpen, !conns.contains(where: { !$0.listed && $0.listError == nil }) else { return }
        pendingOpen = nil
        if panes.contains(where: { $0.key == key }) { openPane(key) }
    }

    // MARK: running

    /// The app came to the front: list every hub, follow its events, read the open panes.
    public func start() {
        guard !running else { return }
        // An app that iOS started while the phone was locked could read no token then (`Vault`):
        // the hubs it could not reach get their connection now.
        if conns.count < settings.hubs.count { rebuildConns() }
        running = true
        for c in conns { startFollowing(c) }
        refreshList()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollOpen()
                try? await Task.sleep(nanoseconds: UInt64(max(self.settings.refreshSeconds, 1)) * 1_000_000_000)
            }
        }
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self?.tick &+= 1
            }
        }
    }

    /// The app left the front: nothing is asked of a hub until it is back.
    public func stop() {
        running = false
        pollTask?.cancel(); pollTask = nil
        tickTask?.cancel(); tickTask = nil
        for c in conns { c.followTask?.cancel(); c.followTask = nil }
    }

    private func startFollowing(_ c: Conn) {
        c.followTask?.cancel()
        c.followTask = Task { [weak self, weak c] in
            while !Task.isCancelled {
                guard let self, let c else { return }
                do {
                    let ev = try await c.api.events(c.cursor, wait: 30)
                    if Task.isCancelled { return }
                    c.cursor = ev.next
                    for e in ev.events where !e.address.isEmpty && !e.kind.isEmpty { self.noteKind(c, e) }
                    if ev.events.contains(where: { $0.kind == "desk" }) { await self.fetchDesk(c) }
                    if !ev.events.isEmpty { self.refreshList(c) }
                } catch let e as ApiError {
                    if Task.isCancelled { return }
                    if e.code == "unauthorized" { self.tokenRefused(c); return }
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                } catch {
                    return
                }
            }
        }
    }

    /// An event's kind, kept for its pane. The event may be ahead of the listing: what was kept
    /// for the same pane at the address it had before goes, so that it cannot come back over this.
    func noteKind(_ c: Conn, _ e: Event) {
        let key = Keys.make(c.id, e.address)
        let id = Follow.id(e.paneId)
        if !id.isEmpty {
            let host = e.address.prefix { $0 != "/" }
            for (k, known) in kindId where known == id && k != key && Keys.hub(k) == c.id && Keys.address(k).prefix(while: { $0 != "/" }) == host {
                kindId[k] = nil
                lastKind[k] = nil
            }
        }
        lastKind[key] = e.kind
        kindId[key] = id.isEmpty ? nil : id
    }

    // MARK: the listing

    public func refreshList() { for c in conns { refreshList(c) } }

    func refreshList(_ c: Conn) {
        if c.listTask != nil { return }
        c.listTask = Task { [weak self, weak c] in
            guard let self, let c else { return }
            await self.list(c)
            c.listTask = nil
        }
    }

    /// One listing of a hub, awaited: hosts, panes, and what comes with them.
    public func list(_ c: Conn) async {
        c.listing = true
        defer { c.listing = false }
        do {
            let hosts = try await c.api.hosts()
            let panes = try await c.api.panes()
            // What the last listing had at each address: what the app remembers by address and
            // never read (a row's mark, a picked row) follows its pane by this.
            var before: [String: String] = [:]
            for p in c.panes where !p.paneId.isEmpty { before[p.key] = p.paneId }
            c.hosts = hosts.map { var h = $0; h.hub = c.id; return h }
            c.panes = panes.map { var p = $0; p.hub = c.id; return p }
            c.listError = nil
            c.listed = true
            c.lastListAt = nowMs
            await fetchTalk(c)
            if c.sharing == nil { await fetchShares(c) }
            if !c.probed {
                // Marked before the first answer: two listings at once (the one a saved hub
                // starts, and a refresh) each found it unasked and asked, twice per sign-in.
                c.probed = true
                c.transcriber = (try? await c.api.hasTranscriber()) ?? false
                c.admin = (try? await c.api.isAdmin()) ?? false
            }
            reconcile(c, before: before)
            openPending()
            await fetchDesk(c)
            await fetchColours(c)
        } catch let e as ApiError {
            c.listError = e.message
            if e.code == "unauthorized" { tokenRefused(c); return }
        } catch {
            c.listError = ApiError.messageFor(0, "offline")
        }
        onListed?()
    }

    /// Every hub listed once, awaited: for a check from outside the running app (background
    /// refresh, a notification's action, the watch asking).
    public func listAll() async {
        for c in conns { await list(c) }
    }

    /// Asks for a listing soon, once per two seconds: a tile lost its pane.
    func listSoon(_ c: Conn) {
        if nowMs - c.lastListAt < 2_000 { return }
        c.lastListAt = nowMs
        refreshList(c)
    }

    /// After a listing. An address is a position, and the host renumbers its panes when one
    /// closes or one is made between them, so everything the app remembers by address follows its
    /// pane by id: a tile whose pane moved goes with it and one whose pane is gone closes, and so
    /// does what is remembered of a pane that is no tile now (its last frame and the id that came
    /// with it, when it was focused, whether its row is picked, its last event). Without this, the
    /// pane that took a closed pane's address would be opened with the closed pane's id and every
    /// read of it refused as another pane's. `before` is the last listing's id per key, for what
    /// never learnt an id of its own.
    func reconcile(_ c: Conn, before: [String: String] = [:]) {
        let open = view.tiles
        var seen = Set(open)
        let rest = (Array(states.keys) + Array(focusedAt.keys) + picked).filter { Keys.hub($0) == c.id && seen.insert($0).inserted }
        let missing = Set(open.filter { states[$0]?.missing == true })
        let online: (String) -> Bool = { name in c.hosts.first { $0.name == name }?.online ?? false }
        let out = Follow.reconcile(c.id, open: open + rest, idOf: { k in
            if let id = self.states[k]?.paneId, !id.isEmpty { return id }
            return before[k] ?? ""
        }, missing: missing, panes: c.panes, hostOnline: online)
        // The gone first: a pane that moved may take a gone one's address.
        for k in out.gone {
            if view.tiles.contains(k) { closeTile(k, release: false) }
            forget(k)
        }
        move(out.moved)

        let kinds = lastKind.keys.filter { Keys.hub($0) == c.id }
        let marks = Follow.reconcile(c.id, open: kinds, idOf: { self.kindId[$0] ?? before[$0] ?? "" }, missing: [], panes: c.panes, hostOnline: online)
        for k in marks.gone { lastKind[k] = nil; kindId[k] = nil }
        var carried: [String: (String, String?)] = [:]
        for old in marks.moved.keys {
            if let kind = lastKind.removeValue(forKey: old) { carried[old] = (kind, kindId.removeValue(forKey: old)) }
        }
        for (old, next) in marks.moved {
            guard let (kind, id) = carried[old] else { continue }
            lastKind[next] = kind
            kindId[next] = id ?? before[old]
        }
    }

    /// Nothing is remembered of the pane that was at `key`; a tile there is closed first.
    func forget(_ key: String) {
        if let s = states.removeValue(forKey: key) {
            s.fitTask?.cancel()
            s.wheelTask?.cancel()
        }
        focusedAt[key] = nil
        picked.removeAll { $0 == key }
    }

    /// A pane about to become a tile at `key`: what is remembered there of another pane, by the
    /// listing's id, is dropped, so the tile starts with nothing and learns its own pane.
    func ownState(_ key: String) {
        guard !view.tiles.contains(key), let s = states[key], !s.paneId.isEmpty,
              let listed = panes.first(where: { $0.key == key }), !listed.paneId.isEmpty, listed.paneId != s.paneId else { return }
        forget(key)
    }

    /// What is remembered of panes carried to their new keys, the tiles with it.
    func move(_ moved: [String: String]) {
        if moved.isEmpty { return }
        var carried: [String: PaneState] = [:]
        var at: [String: Int64] = [:]
        for old in moved.keys {
            carried[old] = states.removeValue(forKey: old)
            at[old] = focusedAt.removeValue(forKey: old)
        }
        for (old, next) in moved {
            if let s = carried[old] { state(next).take(s) }
            if let t = at[old] { focusedAt[next] = t }
        }
        picked = picked.map { moved[$0] ?? $0 }
        view.tiles = view.tiles.map { moved[$0] ?? $0 }
        view.focused = moved[view.focused] ?? view.focused
        if let u = view.unzoomed { view.unzoomed = u.map { moved[$0] ?? $0 } }
    }

    // MARK: reading

    func pollOpen() async {
        guard running else { return }
        let keys = viewVisible ? view.tiles : []
        await withTaskGroup(of: Void.self) { group in
            for k in keys { group.addTask { await self.pollOnce(k) } }
        }
    }

    /// Whether anything shows the tiles: always in regular width, where the view is beside the list.
    @ObservationIgnored public var regularWidth = false
    var viewVisible: Bool { !view.tiles.isEmpty && (viewOpen || regularWidth) && section == .panes }

    private static let clockFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    /// One read of a pane; a 304 leaves the content alone.
    public func pollOnce(_ key: String) async {
        guard let c = conn(of: key) else { return }
        let v = state(key)
        do {
            let r = try await c.api.read(v.address, lines: settings.lines, etag: v.etag)
            if let r, !take(key, r) { return }
            v.missing = false
            v.error = nil
            v.updated = AppModel.clockFormat.string(from: clock())
        } catch let e as ApiError {
            v.error = e.message
            if e.code == "unauthorized" { tokenRefused(c); return }
            // No pane at the address: a tile that knows its pane asks the listing whether it moved
            // or is gone; one that never learnt it has nothing left to show.
            if e.code == "not_found" {
                if v.paneId.isEmpty { closeTile(key, release: false) } else { v.missing = true; listSoon(c) }
            }
        } catch {}
    }

    /// A frame of the pane taken as the view's. False when another pane answers at the address:
    /// nothing of it is taken, and the listing says where this tile's pane went.
    @discardableResult
    func take(_ key: String, _ r: PaneRead) -> Bool {
        let v = state(key)
        if !Follow.own(v.paneId, read: r.pane.paneId) {
            if let c = conn(of: key) { listSoon(c) }
            return false
        }
        if v.paneId.isEmpty { v.paneId = r.pane.paneId }
        let at = nowSeconds
        var p = r.pane
        p.hub = Keys.hub(key)
        v.pane = p
        if r.content != v.content && Lens.changeCounts(firstRead: !v.read, ownAt: v.ownAt, at: at) { v.changedAt = at }
        if r.content != v.content { v.content = r.content }
        v.trimmed = r.trimmed
        v.etag = r.etag
        v.read = true
        return true
    }

    // MARK: sending

    func used() { usedAt = nowMs }

    /// One request for a pane at a time; its answer's frame, when it has one, is the view's next.
    @discardableResult
    func send(_ key: String, _ action: @escaping (Api, String) async throws -> PaneRead?) -> Bool {
        guard let c = conn(of: key) else { return false }
        let v = state(key)
        if v.busy { return false }
        used()
        // What the pane prints next is this client's doing, not the program working on its own.
        v.ownAt = nowSeconds
        v.busy = true
        sendError = nil
        Task { [weak self] in
            guard let self else { return }
            defer {
                v.busy = false
                // What was typed straight in meanwhile goes next.
                self.flushTyped(key)
            }
            do {
                if let frame = try await action(c.api, v.address), self.take(key, frame) {
                    v.missing = false
                    v.error = nil
                    v.updated = AppModel.clockFormat.string(from: self.clock())
                } else {
                    v.etag = nil
                    await self.pollOnce(key)
                }
            } catch let e as ApiError {
                self.sendError = e.message
                if e.code == "unauthorized" { self.tokenRefused(c) }
            } catch {
                self.sendError = "Nothing to send"
            }
        }
        return true
    }

    /// The input line's text to a writable pane, with Enter after it when asked.
    @discardableResult
    public func type(_ key: String, text: String, enter: Bool) -> Bool {
        guard pane(key)?.writable == true else { return false }
        let clean = Input.typed(text)
        if clean.isEmpty && !enter { return false }
        if Input.utf8Length(clean) > Input.maxTextBytes { sendError = ApiError.messageFor(0, "too_large"); return false }
        let lines = settings.lines, label = clientLabel
        let sent = send(key) { api, address in
            let typed = clean.isEmpty ? nil : try await api.type(address, text: clean, lines: lines, client: label)
            return enter ? try await api.key(address, name: "Enter", lines: lines, client: label) : typed
        }
        if sent { touched(key) }
        if sent && enter && !clean.isEmpty && !clean.contains("\n"), let p = pane(key), Commands.isShell(p.command) { remember(clean) }
        return sent
    }

    /// A named key to a writable pane; the grammar where the host says `keys: 2`, the old names elsewhere.
    @discardableResult
    public func key(_ key: String, name: String) -> Bool {
        guard pane(key)?.writable == true, Input.isKey(name) else { return false }
        if (host(of: key)?.keys ?? 0) < 2 && !Input.oldKeys.contains(name) {
            sendError = "This host takes only the plain keys"
            return false
        }
        let lines = settings.lines, label = clientLabel
        let sent = send(key) { api, address in try await api.key(address, name: name, lines: lines, client: label) }
        if sent { touched(key) }
        return sent
    }

    /// A tap where the program has the mouse.
    public func click(_ key: String, x: Int, y: Int) { mouse(key, "left", x, y, 1) }

    /// Wheel notches at the cell, the way a drag scrolls a program that has the mouse. They
    /// queue behind the request in flight and go as one counted request each (50 notches at
    /// most), so a long drag is a few requests and the program keeps up with the hand; the
    /// screen is read again once the queue is empty. Nothing leaves for a pane this client may
    /// not write or whose program did not ask for the mouse.
    public func wheel(_ key: String, up: Bool, x: Int, y: Int, count: Int = 1) {
        guard Wheel.drags(pane(key)), count > 0, Input.isMouse(up ? "wheelup" : "wheeldown", x, y, 1) else { return }
        let v = state(key)
        v.wheel.add(up, x: x, y: y, count: count)
        if v.wheelTask != nil { return }
        v.wheelTask = Task { [weak self] in
            await self?.pumpWheel(key)
            v.wheelTask = nil
        }
    }

    private func pumpWheel(_ key: String) async {
        let v = state(key)
        // A key or a text may be on its way; the notches wait for it.
        while v.busy { try? await Task.sleep(nanoseconds: 25_000_000) }
        guard let c = conn(of: key) else { v.wheel.clear(); return }
        v.busy = true
        v.ownAt = nowSeconds
        used()
        sendError = nil
        defer {
            v.busy = false
            flushTyped(key)
        }
        do {
            repeat {
                while let n = v.wheel.next() {
                    c.wheelCounts = try await Wheel.deliver(c.api, address: v.address, n: n, counted: c.wheelCounts)
                    v.etag = nil
                }
                await pollOnce(key)
            } while v.wheel.size > 0
        } catch let e as ApiError {
            v.wheel.clear()
            sendError = e.message
            if e.code == "unauthorized" { tokenRefused(c) }
        } catch {
            v.wheel.clear()
            sendError = "Nothing to send"
        }
    }

    private func mouse(_ key: String, _ button: String, _ x: Int, _ y: Int, _ count: Int) {
        guard let p = pane(key), p.writable, p.mouse == true, Input.isMouse(button, x, y, count) else { return }
        let label = clientLabel
        send(key) { api, address in
            try await api.mouse(address, button: button, x: x, y: y, count: count, client: label)
            return nil
        }
    }

    func remember(_ line: String) {
        recent = Commands.remembered(recent, line: line)
        store.saveRecent(recent)
    }

    public func forgetRecent() {
        recent = []
        store.saveRecent([])
    }

    /// An answer to a question asked with `muxway ask`: one of the choices the listing carries.
    public func answer(_ key: String, choice: String) {
        guard let p = pane(key), p.writable, p.attention?.choices.contains(choice) == true else {
            sendError = ApiError.messageFor(409, "no_question")
            return
        }
        let c = conn(of: key)
        send(key) { [weak self] api, address in
            try await api.answer(address, choice: choice)
            // The listing is asked for once the hub has taken the answer. Asked for beside it,
            // the listing could come back first and leave the question standing as if it still
            // waited, until something else listed again.
            if let self, let c { await self.list(c) }
            return nil
        }
    }

    /// Parks a pane for later, or wakes it.
    public func later(_ key: String, on: Bool) {
        guard let c = conn(of: key), let p = pane(key), p.writable, host(of: key)?.later == true else {
            sendError = "This host does not park panes"
            return
        }
        // The listing says it at once; the hub's answer and the next listing settle it.
        if let i = c.panes.firstIndex(where: { $0.key == key }) {
            c.panes[i].later = on
            c.panes[i].laterAt = on ? nowSeconds : 0
        }
        if on && view.tiles.contains(key) { closeTile(key, release: false) }
        Task { [weak self] in
            do { try await c.api.later(p.address, on: on) } catch let e as ApiError {
                self?.sendError = e.message
                if e.code == "unauthorized" { self?.tokenRefused(c); return }
            } catch {}
            await self?.list(c)
        }
    }

    /// A parked pane back as a tile.
    public func wake(_ key: String) {
        if pane(key)?.writable == true && host(of: key)?.later == true { later(key, on: false) }
        addPane(key)
    }

    // MARK: making and closing panes

    public var creating = false
    public var createError: String?

    /// One more pane beside `pane` in its window; it becomes a tile.
    public func split(_ pane: Pane) {
        create(pane.hub) { api in try await api.split(pane.host, session: pane.session, window: pane.windowIndex, direction: "h") }
    }

    /// A new session on a host that lets clients start them.
    public func startSession(hub: String, host: String, name: String) {
        guard Api.sessionName.matches(name) else { createError = "A session name is a-z, 0-9, - and _, up to 32"; return }
        create(hub) { api in try await api.newSession(host, name: name) }
    }

    private func create(_ hub: String, _ action: @escaping (Api) async throws -> Pane) {
        guard let c = conn(hub), !creating else { return }
        creating = true
        createError = nil
        Task { [weak self] in
            guard let self else { return }
            defer { self.creating = false }
            do {
                var made = try await action(c.api)
                made.hub = c.id
                await self.list(c)
                self.addPane(made.key)
            } catch let e as ApiError {
                self.createError = e.message
                if e.code == "unauthorized" { self.tokenRefused(c) }
            } catch {}
        }
    }

    /// Closes the pane on its host (its tile goes with the next listing).
    public func closePane(_ key: String) {
        guard let c = conn(of: key), let p = pane(key), p.writable, host(of: key)?.close == true else { return }
        Task { [weak self] in
            do {
                try await c.api.closePane(p.address)
                self?.closeTile(key, release: false)
            } catch let e as ApiError {
                self?.sendError = e.message
                if e.code == "unauthorized" { self?.tokenRefused(c); return }
            } catch {}
            await self?.list(c)
        }
    }

    public var renameError: String?
    public var mailing = false
    public var mailError: String?
    public var shareBusy = false
    public var shareError: String?

    /// Names a pane; an empty name takes the name away.
    public func rename(_ key: String, alias: String, done: @escaping () -> Void) {
        guard let c = conn(of: key), let p = pane(key) else { return }
        guard Lens.alias.matches(alias) else { renameError = ApiError.messageFor(400, "bad_alias"); return }
        renameError = nil
        Task { [weak self] in
            do {
                var named = try await c.api.rename(p.address, alias: alias)
                named.hub = c.id
                self?.states[key]?.pane = named
                await self?.list(c)
                done()
            } catch let e as ApiError {
                self?.renameError = e.message
                if e.code == "unauthorized" { self?.tokenRefused(c) }
            } catch {}
        }
    }
}
