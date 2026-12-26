import Foundation
import MuxwayProtocol

// The pane view: tiles, focus, arrangement, and the size each tile asks of its host.
extension AppModel {
    // MARK: opening and closing tiles

    /// One pane fills the view.
    public func openPane(_ key: String) {
        guard panes.contains(where: { $0.key == key }) else { return }
        if view.tiles.contains(key) {
            focus(key)
        } else {
            setTiles([key], focus: key)
        }
        section = .panes
        viewOpen = true
        used()
        Task { await self.pollOnce(key) }
    }

    /// A row tapped while rows are being picked.
    public func togglePicked(_ key: String) {
        if let i = picked.firstIndex(of: key) { picked.remove(at: i) } else if picked.count < AddMenu.maxTiles { picked.append(key) }
    }

    public func clearPicked() { picked = [] }

    /// The picked rows side by side.
    public func openPicked() {
        let keys = picked.filter { k in panes.contains { $0.key == k } }
        picked = []
        guard let first = keys.first else { return }
        setTiles(keys, focus: first)
        section = .panes
        viewOpen = true
        used()
        for k in keys { Task { await self.pollOnce(k) } }
    }

    func setTiles(_ keys: [String], focus: String, keepArrangement: Bool = false) {
        let before = view.tiles
        for k in keys { ownState(k) }
        view.tiles = Array(keys.prefix(AddMenu.maxTiles))
        view.focused = view.tiles.contains(focus) ? focus : (view.tiles.first ?? "")
        if before.count != view.tiles.count && !keepArrangement {
            // Another count is another arrangement: the preset for it, shares equal.
            if view.arrangement == .custom || !Arrangement.options(view.tiles.count).contains(view.arrangement) { view.arrangement = .row }
            view.custom = nil
            view.weights = [:]
        }
        focusedAt[view.focused] = nowMs
        if view.tiles.isEmpty { viewOpen = false; view.unzoomed = nil }
        deskChanged()
    }

    /// One more tile, focused; with four open it takes the focused tile's place.
    public func addPane(_ key: String) {
        guard panes.contains(where: { $0.key == key }) else { return }
        if view.tiles.contains(key) { focus(key); viewOpen = true; return }
        var tiles = view.tiles
        if tiles.count >= AddMenu.maxTiles {
            let at = view.focusIndex
            keep(tiles[at])
            tiles[at] = key
        } else {
            tiles.append(key)
        }
        view.unzoomed = nil
        setTiles(tiles, focus: key)
        section = .panes
        viewOpen = true
        used()
        Task { await self.pollOnce(key) }
    }

    /// A pane beside the focused one, placed next to its partner as `Beside` lays them.
    public func openBeside(_ key: String, partner: String) {
        guard panes.contains(where: { $0.key == key }) else { return }
        let laid = Beside.lay(view.tiles, at: key, partner: partner, focusedAt: focusedAt)
        setTiles(laid, focus: key)
        section = .panes
        viewOpen = true
        for k in laid { Task { await self.pollOnce(k) } }
    }

    /// The tile goes; the pane stays on its host at the size it was given.
    public func closeTile(_ key: String, release: Bool = false) {
        guard let at = view.tiles.firstIndex(of: key) else { return }
        keep(key)
        var tiles = view.tiles
        tiles.remove(at: at)
        let next = view.focused == key ? (tiles.isEmpty ? "" : tiles[min(at, tiles.count - 1)]) : view.focused
        if view.arrangement == .custom, let custom = view.custom, tiles.count > 1 {
            // A made tree keeps its shape around the hole.
            view.custom = Tiles.prune(custom, at: at)
            view.tiles = tiles
            view.focused = next
            deskChanged()
        } else {
            setTiles(tiles, focus: next)
        }
        states[key]?.want = nil
    }

    public func focus(_ key: String) {
        guard view.tiles.contains(key), view.focused != key else { return }
        view.focused = key
        focusedAt[key] = nowMs
        used()
        deskChanged()
    }

    // MARK: full screen (regular width)

    /// Whether the view holds a split: several tiles, or one zoomed out of several.
    static func split(_ v: ViewState) -> Bool { v.tiles.count > 1 || v.unzoomed != nil }

    /// In regular width, whether the pane view has the whole width and the list is put away. A
    /// split puts the list away by itself, a single pane leaves it beside the view; the owner's
    /// toggle overrides either until the view goes from one tile to several or back. Compact
    /// width has no list beside the view, and the app does not read this there.
    public var fullScreen: Bool { !view.tiles.isEmpty && (fullChoice ?? Self.split(view)) }

    /// The full-screen toggle: in or out.
    public func toggleFullScreen() {
        guard !view.tiles.isEmpty else { return }
        fullChoice = !fullScreen
    }

    /// Out of full screen: the list beside the view again (the back cell and the edge swipe).
    public func showList() {
        guard fullScreen else { return }
        fullChoice = false
    }

    /// Whether the section bar (*Panes*, *Inbox*, *Mail*, *Settings*) stands: wherever a section's
    /// own screen is in front, and not while the pane view has the screen: in compact width
    /// whenever a pane is open, in regular width in full screen, where the list is put away.
    /// With the list beside the pane the list is on the screen, and so is the bar.
    public func sectionBarShown(regular: Bool) -> Bool {
        guard section == .panes, !view.tiles.isEmpty else { return true }
        return regular ? !fullScreen : !viewOpen
    }

    /// Back to the list; the tiles stay as they are for the way back.
    public func back() {
        viewOpen = false
        keepFits()
    }

    /// The pane after or before the focused one in the strip takes the focused tile's place.
    public func cycle(_ by: Int) {
        let strip = stripPanes.map(\.key)
        guard strip.count > 1, let at = strip.firstIndex(of: view.focused) else { return }
        var i = at
        for _ in 0..<strip.count {
            i = (i + by + strip.count) % strip.count
            if !view.tiles.contains(strip[i]) || strip[i] == view.focused { break }
        }
        swapIn(strip[i])
    }

    /// The strip's panes: every listed pane that is not parked, groups pulled together.
    public var stripPanes: [Pane] {
        Groups.pullTogether(panes.filter { !$0.later }, groups: groups, key: { $0.key })
    }

    /// A tab tapped: a pane already a tile takes the focus, another takes the focused tile's place.
    public func swapIn(_ key: String) {
        guard panes.contains(where: { $0.key == key }) else { return }
        if view.tiles.contains(key) { focus(key); return }
        if view.tiles.isEmpty { openPane(key); return }
        var tiles = view.tiles
        let at = view.focusIndex
        keep(tiles[at])
        ownState(key)
        tiles[at] = key
        view.tiles = tiles
        view.focused = key
        focusedAt[key] = nowMs
        used()
        deskChanged()
        Task { await self.pollOnce(key) }
    }

    // MARK: arrangement

    public func setArrangement(_ a: Arrangement) {
        guard Arrangement.options(view.tiles.count).contains(a) else { return }
        view.arrangement = a
        view.custom = nil
        view.weights = [:]
        used()
        deskChanged()
    }

    public func nextArrangement() { setArrangement(view.arrangement.next(view.tiles.count)) }

    public func equalShares() {
        view.weights = [:]
        used()
        deskChanged()
    }

    /// A divider dragged: the shares of the split named `key`, child `k` and its neighbour.
    public func drag(split key: String, count: Int, k: Int, delta: Double) {
        let now = view.weights[key] ?? Tiles.equal(count)
        guard now.count == count else { return }
        view.weights[key] = Tiles.drag(now, k: k, delta: delta)
        used()
        deskChanged()
    }

    /// Two tiles change places.
    public func swapTiles(_ a: String, _ b: String) {
        guard let i = view.tiles.firstIndex(of: a), let j = view.tiles.firstIndex(of: b), i != j else { return }
        view.tiles.swapAt(i, j)
        used()
        deskChanged()
    }

    public var zoomed: Bool { view.unzoomed != nil && view.tiles.count == 1 }

    /// Whether the zoom has anything to do: several tiles to zoom into, or mates to zoom out to.
    public var canZoom: Bool {
        view.tiles.count > 1 || TileFit.zoomOut(view.focused, saved: view.unzoomed, panes: panes, max: AddMenu.maxTiles) != nil
    }

    /// The focused tile alone, or back to the tiles it came from (else its window's panes).
    public func zoom() {
        if view.tiles.count > 1 {
            let from = view.tiles, focused = view.focused
            for k in from where k != focused { keep(k) }
            setTiles([focused], focus: focused)
            view.unzoomed = from
        } else if let back = TileFit.zoomOut(view.focused, saved: view.unzoomed, panes: panes, max: AddMenu.maxTiles) {
            let focused = view.focused
            view.unzoomed = nil
            setTiles(back, focus: focused)
            for k in back { Task { await self.pollOnce(k) } }
        }
        used()
    }

    // MARK: the size

    /// The tiles whose size another tile of their window carries.
    public var heldTiles: Set<String> {
        TileFit.oneWindow(view.tiles, panes: panes) != nil ? [] : TileFit.held(view.tiles, focused: view.focused)
    }

    /// Who holds the tile's size, for its header.
    public func held(_ key: String) -> Held {
        guard let p = states[key]?.pane ?? pane(key), p.writable, let v = states[key] else { return .none }
        let shared = heldTiles.contains(key)
        let windowFit = TileFit.oneWindow(view.tiles, panes: panes) != nil
        let held = TileFit.heldSize(shared: shared, said: v.fitHeld, windowFit: windowFit, expected: windowFit ? v.want : nil,
                                    width: p.width, height: p.height, fitKey: v.fitKey)
        if shared { return .host }
        return Held.of(heldSize: held, sized: p.sizedBy, label: clientLabel)
    }

    /// A tile measured itself: `cols` by `rows` cells at the text setting. A writable pane
    /// follows its tile; what is asked of the host depends on what else of its window is open.
    public func measured(_ key: String, cols: Int, rows: Int) {
        guard let p = pane(key) else { return }
        let v = state(key)
        v.want = WindowLayout.Size(cols: cols, rows: rows)
        if let ids = TileFit.oneWindow(view.tiles, panes: panes) {
            // Every pane of one window: the window fits as one, laid out as the tiles are.
            let sizes = view.tiles.compactMap { states[$0]?.want }
            guard sizes.count == view.tiles.count,
                  let lead = view.tiles.first(where: { k in panes.contains { $0.key == k && $0.writable } }),
                  let exact = try? WindowLayout.exact(view.tree, sizes: sizes, ids: ids) else { return }
            let move = TileFit.movable(view.tiles, panes: panes) && host(of: lead)?.move == true
            fit(lead, cols: clamp(exact.cols, 20, 500), rows: clamp(exact.rows, 5, 300), window: true, layout: exact.layout,
                mates: view.tiles, move: move)
            return
        }
        guard p.writable else { return }
        if heldTiles.contains(key) { keep(key); return }
        let again = Refit.wanted(held(key), lastAt: v.lastRefit, now: nowMs) && nowMs - usedAt < 1_000
        if again { v.lastRefit = nowMs }
        fit(key, cols: clamp(cols, 20, 500), rows: clamp(rows, 5, 300), again: again, window: true, zoom: TileFit.siblings(key, panes: panes))
    }

    private func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(max(v, lo), hi) }

    /// The owner touched the tile: with another client holding its size, this one's goes again.
    public func touched(_ key: String) {
        used()
        guard let v = states[key], let want = v.want else { return }
        if Refit.wanted(held(key), lastAt: v.lastRefit, now: nowMs) { measured(key, cols: want.cols, rows: want.rows) }
    }

    func fit(_ key: String, cols: Int, rows: Int, again: Bool = false, window: Bool = false, zoom: Bool = false, layout: String? = nil,
             mates: [String] = [], move: Bool = false) {
        guard let c = conn(of: key) else { return }
        let v = state(key)
        let sizeKey = "\(cols)x\(rows)\(window ? " window" : "")\(zoom ? " zoom" : "")\(layout.map { " \($0)" } ?? "")"
        // Once per size, unless asked again, or the host drifted from it (another terminal sized
        // the window): then once more, after twenty seconds, and no further on its own, so two
        // clients never fight over a window; the header shows the drift and a touch sends again.
        let drifted = layout == nil && (v.pane.map { $0.width != cols || $0.height != rows } ?? false)
        let stale = nowMs - v.fitAt > 20_000
        if again { v.fitRetried = false }
        if v.fitKey == sizeKey && !again && !(drifted && stale && !v.fitRetried) { return }
        if v.fitKey == sizeKey && !again { v.fitRetried = true }
        v.fitTask?.cancel()
        v.fitKey = sizeKey
        let label = clientLabel
        v.fitTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            var tries = 0
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    v.ownAt = self.nowSeconds
                    let r = try await c.api.resize(v.address, cols: cols, rows: rows, window: window, zoom: zoom, layout: layout, client: label, move: move)
                    v.fitAt = self.nowMs
                    v.fitted = true
                    v.fitHeld = r.held
                    var p = r.pane
                    p.hub = c.id
                    v.pane = p
                    v.etag = nil
                    for m in mates { if let s = self.states[m], s !== v { s.ownAt = v.ownAt; s.etag = nil } }
                    let moved = r.panes.isEmpty ? [:] : self.follow(c, key, r.panes)
                    let lead = moved[key] ?? key
                    await self.pollOnce(lead)
                    for m in mates { let k = moved[m] ?? m; if k != lead { Task { await self.pollOnce(k) } } }
                    if r.layoutDropped { self.refreshList(c) }
                    return
                } catch let e as ApiError {
                    if e.code == "rate_limited" && tries < 3 {
                        tries += 1
                        try? await Task.sleep(nanoseconds: 1_100_000_000)
                        continue
                    }
                    v.error = e.message
                    if e.code == "unauthorized" { self.tokenRefused(c) }
                    return
                } catch {
                    return
                }
            }
        }
    }

    /// The host moved the window's panes into the layout's order, so their addresses changed: the
    /// listing takes the answer and the open tiles follow their panes by id. Old keys to new.
    private func follow(_ c: Conn, _ key: String, _ panes: [Pane]) -> [String: String] {
        let fresh = panes.map { p -> Pane in var q = p; q.hub = c.id; return q }
        guard let first = fresh.first else { return [:] }
        var byId: [String: Pane] = [:]
        for p in fresh where !p.paneId.isEmpty { byId[p.paneId] = p }
        var before: [String: String] = [:]
        for p in c.panes { before[p.key] = p.paneId }
        c.panes = c.panes.map { p in p.host == first.host ? (byId[p.paneId] ?? p) : p }
        var moved: [String: String] = [:]
        for k in view.tiles {
            guard let id = before[k] ?? states[k]?.pane?.paneId, let next = byId[id]?.key, next != k else { continue }
            moved[k] = next
        }
        move(moved)
        return moved
    }

    /// A tile gone while the view stays: the pane keeps the size it was given.
    func keep(_ key: String) { states[key]?.fitTask?.cancel() }

    /// The view is left: every pane it sized keeps the size it was given. Nothing is handed back.
    func keepFits() { for k in states.keys { keep(k) } }

    /// Gives the pane's window back to tmux, if this app ever sized it.
    public func release(_ key: String) {
        guard let c = conn(of: key), let v = states[key] else { return }
        v.fitTask?.cancel()
        v.fitKey = ""
        v.fitAt = 0
        v.fitRetried = false
        v.fitHeld = false
        guard v.fitted else { return }
        v.fitted = false
        v.ownAt = nowSeconds
        Task {
            try? await c.api.release(v.address)
            v.etag = nil
        }
    }

    // MARK: the desk

    public func hasDesk(_ hub: String) -> Bool { conn(hub).map { $0.deskAsked && $0.desk != nil && Desks.holds($0.desk) } ?? false }

    func fetchDesk(_ c: Conn) async {
        do {
            if let got = try await c.api.desk(c.deskEtag) {
                c.desk = got.desk
                c.deskEtag = got.etag
            }
            c.deskAsked = true
        } catch let e as ApiError {
            // A hub older than desks: the row is hidden.
            if e.code == "not_found" { c.desk = nil; c.deskAsked = true }
        } catch {}
    }

    /// The desk's panes as the tiles, arranged as it says.
    public func openDesk(_ hub: String) {
        guard let c = conn(hub), let d = c.desk else { return }
        let keys = Desks.panesOf(d).map { Keys.make(c.id, $0) }.filter { k in panes.contains { $0.key == k && !$0.later } }
        guard let first = keys.first else { notice = "The desk's panes are gone"; return }
        let focus = Keys.make(c.id, d.focused)
        view.tiles = Array(keys.prefix(AddMenu.maxTiles))
        view.focused = view.tiles.contains(focus) ? focus : first
        view.unzoomed = nil
        let n = view.tiles.count
        view.arrangement = Arrangement.from(d.arrangement, n: n) ?? .row
        view.custom = nil
        view.weights = [:]
        if let tree = d.tree, Desks.validTree(tree, n: n), Desks.validWeights(d.weights) {
            if view.arrangement == .custom { view.custom = tree }
            view.weights = d.weights
        } else if view.arrangement == .custom {
            view.arrangement = .row
        }
        deskBaseline = d
        section = .panes
        viewOpen = true
        for k in view.tiles { Task { await self.pollOnce(k) } }
    }

    /// The view as a desk: the focused tile's hub's panes, the focus, the arrangement.
    private func deskOf(_ hub: String) -> Desk {
        let mine = view.tiles.filter { Keys.hub($0) == hub || (hub == conns.first?.id && Keys.hub($0).isEmpty) }
        let whole = mine.count == view.tiles.count
        return Desk(view: "panes", panes: mine.map(Keys.address), focused: Keys.address(view.focused),
                    arrangement: whole ? view.arrangement.word : Arrangement.row.word,
                    tree: whole && view.tiles.count > 1 ? view.tree : nil, weights: whole ? view.weights : [:])
    }

    /// The view changed: half a second later the focused tile's hub is told, unless it has it.
    func deskChanged() {
        deskTask?.cancel()
        guard !view.tiles.isEmpty, let c = conn(of: view.focused), c.deskAsked, c.desk != nil || c.deskEtag != nil, !c.deskReadOnly else { return }
        deskTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Desks.debounceMs) * 1_000_000)
            guard let self, !Task.isCancelled else { return }
            let d = self.deskOf(c.id)
            if Desks.same(d, b: c.desk) || Desks.same(d, b: self.deskBaseline) { return }
            do {
                let put = try await c.api.putDesk(d)
                c.desk = put
                c.deskEtag = nil
                self.deskBaseline = put
            } catch let e as ApiError {
                if e.code == "read_only" || e.code == "forbidden" || e.code == "not_found" { c.deskReadOnly = true }
                if e.code == "unauthorized" { self.tokenRefused(c) }
            } catch {}
        }
    }

    func fetchColours(_ c: Conn) async {
        if c.noColours || !c.panes.contains(where: \.writable) { return }
        do {
            if let got = try await c.api.colours(c.coloursEtag) {
                c.colours = got.map
                c.coloursEtag = got.etag
            }
        } catch let e as ApiError {
            if e.code == "not_found" { c.noColours = true }
        } catch {}
    }
}
