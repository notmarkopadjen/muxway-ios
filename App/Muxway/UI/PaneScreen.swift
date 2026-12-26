import MuxwayClient
import MuxwayProtocol
import SwiftUI

/// The pane view: the strip of open panes, up to four tiles, and the deck (the parked row, the
/// keys, the command row, the input line) for the focused one.
struct PaneScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var h
    @EnvironmentObject private var chrome: ChromeState
    /// Whether the deck (the line, the commands, the keys) is out: the bar's keyboard cell says.
    /// Put away by default in compact width, so the pane has the screen down to its bottom; out
    /// by default in regular width. Each width keeps its own.
    @State private var deckOutCompact = false
    @State private var deckOutRegular = true
    @State private var closing: String?
    @State private var typing = false

    private var focused: Pane? { model.pane(model.view.focused) }

    var body: some View {
        @Bindable var model = model
        GeometryReader { g in
            // The fold lying across, while the device sits like a laptop: the tiles take what is
            // above it and the deck what is below. While the line is being typed into, the
            // keyboard has the part below the fold and the deck rides above it with the tiles.
            let fold = PaneScreen.fold(g, vertical: false)
            let seat = keyboardUp || !deckShown ? nil : TileLayout.seat(height: g.size.height, fold: fold)
            // One deck in one place, seated or not: the input line is the same view when the
            // layout changes under it, so it keeps the keyboard. (As two decks, one per layout,
            // the keyboard coming up left the seat, which took the line being typed into away
            // with its deck: the line never took the keyboard on a seated iPhone Duo.) Seated,
            // the deck's place is everything below the fold, the deck at its top, and the tiles
            // end above the fold.
            VStack(spacing: 0) { top }
                .padding(.bottom, seat.map { CGFloat($0.deck - $0.tiles) } ?? 0)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if deckShown {
                        Deck(showKeys: true, typing: $typing)
                            .frame(height: seat.map { max(g.size.height - CGFloat($0.deck), 0) }, alignment: .top)
                    }
                }
        }
        .background(theme.bg)
        // Direct typing: an input of its own, with no field to see, that takes the keyboard when
        // the pane's cursor is pressed and hands every press to the focused pane.
        .background {
            DirectTyping(on: $chrome.direct, dark: theme.tokens.dark) { typed in
                _ = model.direct(model.view.focused, typed)
            }
            .frame(width: 1, height: 1)
        }
        .onChange(of: model.view.focused) { _, _ in
            // Direct typing follows the focus only to a pane it may write.
            if chrome.direct && focused?.writable != true { chrome.direct = false }
        }
        .onDisappear { chrome.direct = false }
        // The line goes with the deck: it no longer has the keyboard, and the tiles measure again.
        .onChange(of: deckShown) { _, shown in if !shown { typing = false } }
        // The two pane chords of every client, for a hardware keyboard; the system lists them
        // while Command is held.
        .background {
            Group {
                Button("Next pane") { model.cycle(1) }.keyboardShortcut("]", modifiers: .control)
                Button("Previous pane") { model.cycle(-1) }.keyboardShortcut("[", modifiers: .control)
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
        .sheet(item: $model.sheet) { target in
            Group {
                switch target {
                case .mail(let key): MailSheet(key: key)
                case .name(let key): NameSheet(key: key)
                case .share(let key): ShareSheet(key: key)
                }
            }
            .environment(\.theme, theme)
            .fontDesign(.monospaced)
        }
        .confirmationDialog(closeTitle, isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } }), titleVisibility: .visible) {
            Button(closeTitle, role: .destructive) { if let k = closing { model.closePane(k) } }
            Button("Cancel", role: .cancel) {}
        }
        // In regular width the list stands beside the pane and there is nothing to go back to,
        // except in full screen, where back brings the list in again.
        .appBar("pane", title: focused?.tab ?? "pane", signature: barSignature,
                active: model.section == .panes && (model.viewOpen || h == .regular),
                back: h == .compact ? { model.back() } : (full ? { model.showList() } : nil), actions: { actions })
    }

    /// Regular width with the list put away: the pane view has the whole width.
    private var full: Bool { h == .regular && model.fullScreen }

    /// The deck stands under the tiles while the keyboard cell has it out.
    private var deckShown: Bool { h == .regular ? deckOutRegular : deckOutCompact }

    /// The keyboard is up for this view: the line has it, or the pane does (direct typing).
    private var keyboardUp: Bool { typing || chrome.direct }

    private var top: some View {
        VStack(spacing: 0) {
            // In regular width the list beside the view is the strip; in full screen the strip is back.
            if h == .compact || full { PaneStrip() }
            Rectangle().fill(theme.rule).frame(height: 1)
            TilesArea(keyboardUp: keyboardUp)
                .overlay(alignment: .leading) {
                    // Full screen: the swipe from the leading edge brings the list in, as back
                    // does. A strip of its own over the tiles' edge, so a tile's body, which
                    // scrolls, does not take the touch first.
                    if full {
                        Color.clear
                            .frame(width: 24)
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 20).onEnded { d in
                                if d.translation.width > 60, d.translation.width > 2 * abs(d.translation.height) { model.showList() }
                            })
                            .accessibilityHidden(true)
                    }
                }
        }
    }

    private var closeTitle: String {
        guard let k = closing, let p = model.pane(k) else { return "Close the pane" }
        return p.last ? "End session \(p.session)" : "Close the pane on \(p.host)"
    }

    private var barSignature: String {
        let p = focused
        return "\(model.view.focused) \(model.view.tiles.count) \(p?.writable ?? false) \(p?.later ?? false) \(model.canZoom) \(deckOutCompact) \(deckOutRegular) \(h == .regular) \(model.view.arrangement.word) \(full) \(model.stripPanes.count > 1)"
    }

    private var actions: [BarAction] {
        let key = model.view.focused
        let pane = focused
        let host = model.host(of: key)
        let writable = pane?.writable == true
        var out: [BarAction] = []
        // In regular width the first cell: the list put away and back. A split puts it away by
        // itself (docs/features/pane-view.md, *Full screen*).
        let regular = h == .regular
        if regular {
            out.append(BarAction(id: "full", title: "Full screen", glyph: "↔", icon: .full, on: full) { model.toggleFullScreen() })
        }
        out.append(BarAction(id: "later", title: "Later", glyph: "z", icon: .later, disabled: !(writable && host?.later == true)) { model.later(key, on: true) })
        // The keyboard cell: the whole deck (the line, the commands, the keys) comes and goes
        // with it, in either width; direct typing needs none of it.
        out.append(BarAction(id: "keys", title: "Input and keys", glyph: "K", icon: .keys, on: deckShown) {
            if regular { deckOutRegular.toggle() } else { deckOutCompact.toggle() }
            if deckShown { chrome.direct = false }
        })
        // The bar's cells end here: full screen, later and the keyboard. All else is a row of
        // the three dots' menu. The next pane is a swipe across the pane's body and a chord on a
        // keyboard; the two rows keep it for whoever can do neither (VoiceOver).
        let cells = out.count
        let several = model.stripPanes.count > 1
        out.append(BarAction(id: "next", title: "Next pane", glyph: ">", disabled: !several) { model.cycle(1) })
        out.append(BarAction(id: "previous", title: "Previous pane", glyph: "<", disabled: !several) { model.cycle(-1) })
        if model.view.tiles.count > 1 {
            out.append(BarAction(id: "arrange", title: "Arrangement: \(model.view.arrangement.next(model.view.tiles.count).word)", glyph: "▦", icon: .arrange) { model.nextArrangement() })
            out.append(BarAction(id: "equal", title: "Equal shares", glyph: "=", icon: .equal) { model.equalShares() })
        }
        if model.canZoom { out.append(BarAction(id: "zoom", title: model.view.tiles.count > 1 ? "Zoom" : "Zoom out", glyph: "⊡", icon: .zoom) { model.zoom() }) }
        if model.view.tiles.count > 1 { out.append(BarAction(id: "closeTile", title: "Close this tile", glyph: "x", icon: .closeTile) { model.closeTile(key) }) }
        if host?.mail == true { out.append(BarAction(id: "mail", title: "Mail", glyph: "@", icon: .mail) { model.sheet = .mail(key) }) }
        if writable && host?.rename == true { out.append(BarAction(id: "name", title: "Rename", glyph: "n", icon: .name) { model.sheet = .name(key) }) }
        if writable && model.conn(pane?.hub ?? "")?.sharing == true { out.append(BarAction(id: "share", title: "Share", glyph: "⇗", icon: .share) { model.sheet = .share(key) }) }
        if writable && host?.close == true {
            out.append(BarAction(id: "close", title: pane?.last == true ? "End session" : "Close pane on host", glyph: "×", icon: .close, destructive: true) { closing = key })
        }
        for i in out.indices.dropFirst(cells) { out[i].menuOnly = true }
        return out
    }

    /// The fold as the system reports it for this view: a division region, active while the
    /// device is partly folded. `vertical` picks the one that stands upright, or lies across.
    static func fold(_ g: GeometryProxy, vertical: Bool) -> TileLayout.Fold? {
        for region in g.reservedRegions(kind: .division, options: .includeInactive) {
            let f = region.frame
            let fold = TileLayout.Fold(frame: Tiles.Rect(x: f.minX, y: f.minY, w: f.width, h: f.height), active: region.isActive)
            if fold.vertical == vertical { return fold }
        }
        return nil
    }
}

/// The open and awake panes as tabs, painted with their state: `[1 claude]*`.
struct PaneStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let _ = model.tick
        let panes = model.stripPanes
        let groups = model.groups
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(panes.enumerated()), id: \.element.key) { i, p in
                        tab(i + 1, p, group: groups[p.key]).id(p.key)
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 2)
            }
            .onChange(of: model.view.focused, initial: true) { _, k in withAnimation(nil) { proxy.scrollTo(k, anchor: .center) } }
        }
        .clipped()
        .background(theme.bg)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Open panes")
    }

    private func tab(_ n: Int, _ p: Pane, group: Int?) -> some View {
        let status = model.status(p)
        let on = p.key == model.view.focused
        let open = model.view.tiles.contains(p.key)
        let hot = status == .waiting
        // The state's glyph, as the list's row and the tile's header show it: working, waiting,
        // done or quiet, seen without opening the pane.
        return Button { model.swapIn(p.key) } label: {
            HStack(spacing: 5) {
                StatusMark(status: status, kind: p.attention?.kind, size: 13, inverted: on)
                if let c = DirColour.color(model.colour(of: p), theme) { Rectangle().fill(on ? theme.bg : c).frame(width: 2, height: 14) }
                Text("\(n) \(p.tab)").lineLimit(1)
                if let mail = p.mail { Text(" ✉\(mail.unread)").foregroundStyle(on ? theme.bg : theme.talk) }
            }
            .font(Term.ui(13, bold: on || open))
            .foregroundStyle(on ? theme.bg : (hot ? theme.bright : theme.ink))
            .padding(.horizontal, 6).padding(.vertical, 4)
            .overlay(Rectangle().stroke(on ? theme.ink : (open ? theme.rule : .clear), lineWidth: 1))
            .background(on ? theme.ink : theme.bg)
            .overlay(alignment: .bottom) { if group != nil { Rectangle().fill(theme.talk).frame(height: 2) } }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { PaneMenu(pane: p, model: model) }
        .accessibilityLabel(p.tab)
        .accessibilityValue("\(Lens.word(status, p.attention?.kind) ?? "quiet")\(open ? ", open" : "")")
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .accessibilityIdentifier("tab.\(p.address)")
    }
}

/// The tiles in their tree of splits, the fold respected, bars between them to drag.
private struct TilesArea: View {
    let keyboardUp: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { g in
            let view = model.view
            let fold = PaneScreen.fold(g, vertical: true) ?? PaneScreen.fold(g, vertical: false)
            let placed = TileLayout.place(view.tree, weights: view.weights, width: g.size.width, height: g.size.height, fold: fold)
            ZStack(alignment: .topLeading) {
                ForEach(Array(view.tiles.enumerated()), id: \.element) { i, key in
                    if let p = placed[i] {
                        TileView(state: model.state(key), focused: key == view.focused, alone: view.tiles.count == 1,
                                 headerGap: p.headerGap, keyboardUp: keyboardUp)
                            .frame(width: max(p.frame.w, 0), height: max(p.frame.h, 0))
                            .offset(x: p.frame.x, y: p.frame.y)
                    }
                }
                // A bar on an active fold is the fold's: it cannot be dragged off it.
                if fold?.active != true {
                    ForEach(TileLayout.handles(view.tree, weights: view.weights), id: \.self) { handle in
                        DividerHandle(handle: handle, size: g.size)
                    }
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .background {
                // For the UI tests alone (`-debugRegions YES`, a debug build): what the system
                // reports for this view, so a test can check the fold's place against the screen.
                // Behind the tiles, not over them, so a tile's own elements stay hittable.
                if DebugRegions.on {
                    Color.clear
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityIdentifier("debug.regions")
                        .accessibilityValue(TilesArea.describe(g, tree: view.tree, weights: view.weights, placed: placed))
                }
            }
            .contentShape(Rectangle())
            // A swipe across the body: the next or the previous pane. One that starts at the
            // leading edge is the back swipe: the system's in compact width, and in full screen
            // the edge strip's (`PaneScreen.top`), which brings the list in again.
            .simultaneousGesture(DragGesture(minimumDistance: 60).onEnded { d in
                guard abs(d.translation.width) > 2.5 * abs(d.translation.height), abs(d.translation.width) > 90 else { return }
                guard d.startLocation.x > 32 else { return }
                model.cycle(d.translation.width < 0 ? 1 : -1)
            })
        }
    }
}

extension TilesArea {
    /// `size WxH; division x,y,w,h on|off; occlusion x,y,w,h on|off; …`, in the view's own points,
    /// then the layout's other inputs and its answer: `at x,y` (the view's place on the screen),
    /// `tree …`, `weights …`, and a `tile i x,y,w,h` for each frame `TileLayout.place` gave.
    static func describe(_ g: GeometryProxy, tree: WindowLayout.Node, weights: [String: [Double]], placed: [Int: TileLayout.Placed]) -> String {
        func shape(_ n: WindowLayout.Node) -> String {
            switch n {
            case .leaf(let index): return "\(index)"
            case .split(let horizontal, let children, _): return (horizontal ? "row(" : "column(") + children.map(shape).joined(separator: " ") + ")"
            }
        }
        let origin = g.frame(in: .global)
        let shares = weights.keys.sorted().map { key in "\(key)=" + (weights[key] ?? []).map { String(format: "%.3f", $0) }.joined(separator: "/") }
        let layout = ["at \(Int(origin.minX)),\(Int(origin.minY))", "tree \(shape(tree))", "weights \(shares.isEmpty ? "equal" : shares.joined(separator: ","))"]
            + placed.keys.sorted().map { i in
                let f = placed[i]!.frame
                return "tile \(i) \(Int(f.x)),\(Int(f.y)),\(Int(f.w)),\(Int(f.h))"
            }
        return describe(g) + "; " + layout.joined(separator: "; ")
    }

    static func describe(_ g: GeometryProxy) -> String {
        func text(_ name: String, _ f: CGRect, _ on: Bool) -> String {
            "\(name) \(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height)) \(on ? "on" : "off")"
        }
        let divisions = g.reservedRegions(kind: .division, options: .includeInactive).map { text("division", $0.frame, $0.isActive) }
        let occlusions = g.reservedRegions(kind: .occlusion, options: .includeInactive).map { text("occlusion", $0.frame, $0.isActive) }
        let parts = ["size \(Int(g.size.width))x\(Int(g.size.height))"] + divisions + occlusions
        return parts.joined(separator: "; ")
    }
}

private struct DividerHandle: View {
    let handle: TileLayout.Handle
    let size: CGSize
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var last: CGFloat = 0

    var body: some View {
        let thick: CGFloat = 22
        let w = handle.horizontal ? thick : (handle.to - handle.from) * size.width
        let hgt = handle.horizontal ? (handle.to - handle.from) * size.height : thick
        let x = handle.horizontal ? handle.at * size.width - thick / 2 : handle.from * size.width
        let y = handle.horizontal ? handle.from * size.height : handle.at * size.height - thick / 2
        Color.clear
            .frame(width: max(w, 0), height: max(hgt, 0))
            .contentShape(Rectangle())
            .offset(x: x, y: y)
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                .onChanged { d in
                    let moved = handle.horizontal ? d.translation.width : d.translation.height
                    let length = (handle.horizontal ? size.width : size.height) * handle.along
                    guard length > 0 else { return }
                    model.drag(split: handle.key, count: handle.count, k: handle.k, delta: Double((moved - last) / length))
                    last = moved
                }
                .onEnded { _ in last = 0 })
            .accessibilityElement()
            .accessibilityLabel("Divider")
            .accessibilityHint("Drag to change the tiles' shares")
            .accessibilityAdjustableAction { direction in
                model.drag(split: handle.key, count: handle.count, k: handle.k, delta: direction == .increment ? 0.05 : -0.05)
            }
    }
}

/// One tile: a header that says what the pane is and how it is, and its body.
struct TileView: View {
    let state: PaneState
    let focused: Bool
    let alone: Bool
    let headerGap: ClosedRange<Double>?
    let keyboardUp: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @EnvironmentObject private var chrome: ChromeState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var typeScale: CGFloat = 1
    @State private var zoom: CGFloat = 1
    @State private var pinch: CGFloat = 1
    @State private var warm = false
    @State private var bodyWidth: CGFloat = 0

    var body: some View {
        let _ = model.tick
        let pane = state.pane ?? model.pane(state.key)
        let status = pane.map { model.status($0) } ?? .quiet
        let hot = status == .waiting
        let held = model.held(state.key)
        let shared = model.heldTiles.contains(state.key)
        let text = CGFloat(model.settings.textSize) * min(typeScale, 2)
        // The size at which the pane's own columns fit this tile.
        let fitSize: CGFloat = {
            guard let cols = pane?.width, cols > 0, bodyWidth > 0 else { return text }
            return (bodyWidth - 2 * TerminalView.inset) / CGFloat(cols) * 2048 / 1233
        }()
        let drawn = TileScale.of(fitting: pane?.writable == true && !shared, held: held != .none, reflow: model.settings.reflow,
                                 text: Double(text), fit: Double(fitSize), zoom: Double(zoom * pinch))
        VStack(spacing: 0) {
            header(pane, status: status, held: held)
            Rectangle().fill(theme.rule).frame(height: 1)
            if let question = pane?.attention, pane?.writable == true, !Input.choices(question.choices).isEmpty {
                ChoiceRow(key: state.key, attention: question)
            }
            ZStack {
                TerminalView(state: state, drawSize: CGFloat(drawn.draw), cellSize: CGFloat(drawn.cell),
                             cols: drawn.paneCols ? 0 : max(Int((bodyWidth - 2 * TerminalView.inset) / Term.cell(CGFloat(drawn.draw)).width), 1),
                             showCursor: focused, measure: !keyboardUp && pane != nil, wheel: Wheel.drags(pane),
                             onMeasure: { cols, rows in model.measured(state.key, cols: cols, rows: rows) },
                             onTap: { col, row in
                                 model.focus(state.key)
                                 model.touched(state.key)
                                 if pane?.mouse == true, pane?.writable == true, row >= 1 { model.click(state.key, x: col, y: row) }
                                 // On the cursor's row (a row either side, a row is small to
                                 // hit): the keyboard comes up and types straight into the pane.
                                 // Anywhere else the keyboard goes away, whoever had it.
                                 if let pane, pane.writable, TileView.onCursorRow(pane, row: row) {
                                     chrome.direct = true
                                 } else {
                                     SoftKeyboard.dismiss()
                                     chrome.direct = false
                                 }
                             },
                             onWheel: { up, count, x, y in
                                 model.focus(state.key)
                                 model.touched(state.key)
                                 model.wheel(state.key, up: up, x: x, y: y, count: count)
                             })
                    // Measured in whole points, down (a fit never asks for more than the tile has),
                    // and only when that changes: read in a GeometryReader and written back with
                    // an onChange, the width changed again with the layout it changed, "onChange(of:
                    // CGFloat) action tried to update multiple times per frame" (2026-12-08).
                    .onGeometryChange(for: CGFloat.self) { b in b.size.width.rounded(.down) } action: { w in
                        if bodyWidth != w { bodyWidth = w }
                    }
                    .opacity(warm || !model.settings.effects || reduceMotion ? 1 : 0.15)
                if let error = state.error, !state.read {
                    Text(error).font(Term.ui(13)).foregroundStyle(theme.alert).padding(12)
                }
            }
            .gesture(MagnifyGesture().onChanged { v in pinch = v.magnification }.onEnded { v in
                zoom = min(max(zoom * v.magnification, 0.5), 3)
                pinch = 1
            })
        }
        // A tile shorter than its header and its question (the part-folded Duo with the keyboard
        // up left one 71 pt) keeps them in sight from its top and gives up the body's rows; never
        // centred over its edges, where the header stood above the tile and the body under the
        // question's row (2026-12-09).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipped()
        .background(theme.bg)
        .overlay(Rectangle().stroke(hot ? theme.bright : (focused && !alone ? theme.ink : theme.rule), lineWidth: focused && !alone ? 2 : 1))
        .padding(alone ? 0 : 2)
        .onAppear {
            // A tube warming up: the body comes up from dark, once, unless motion is reduced.
            if model.settings.effects && !reduceMotion { withAnimation(.easeOut(duration: 0.6)) { warm = true } } else { warm = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tile.\(state.address)")
    }

    /// Whether a tap's screen row is the cursor's, or the row above or below it.
    static func onCursorRow(_ pane: Pane, row: Int) -> Bool {
        pane.cursorY > 0 && row >= 1 && abs(row - pane.cursorY) <= 1
    }

    private func header(_ pane: Pane?, status: Lens.Status, held: Held) -> some View {
        let hot = status == .waiting
        let word = Lens.word(status, pane?.attention?.kind)
        let host = model.host(of: state.key)
        let size = pane.map { "\($0.width)×\($0.height)" } ?? ""
        // A narrow tile keeps the state's mark, the name and the controls; the rest is in the menu.
        let wide = bodyWidth >= 300
        return HStack(spacing: 6) {
            // The state first, as on the web: the ring, the chip, the check, or its place kept.
            StatusMark(status: status, kind: pane?.attention?.kind, size: 16)
            if let c = DirColour.color(model.colour(of: pane), theme) { Rectangle().fill(c).frame(width: 2, height: 16) }
            if let pane, Lens.isClaude(pane) { ClaudeMark().fill(theme.claude).frame(width: 11, height: 11) }
            Text(pane?.tab ?? state.address).font(Term.ui(13, bold: true))
                .foregroundStyle(hot ? theme.bg : theme.ink).background(hot ? theme.bright : theme.bg)
                .lineLimit(1)
                .layoutPriority(2)
            if wide, let folder = pane.flatMap(Lens.folder) { Text(folder).font(Term.ui(11)).foregroundStyle(theme.dim).lineLimit(1) }
            if pane?.writable == false { Text(wide ? "read only" : "ro").font(Term.ui(11)).foregroundStyle(theme.dim).lineLimit(1) }
            if focused && chrome.direct {
                Text(wide ? "▮ DIRECT" : "▮").font(Term.ui(11, bold: true)).foregroundStyle(theme.bright).lineLimit(1).fixedSize()
                    .accessibilityLabel("Typing straight into the pane")
                    .accessibilityIdentifier("direct")
            }
            if wide, let n = pane?.shared, n > 0 { Text("⇗\(n)").font(Term.ui(11)).foregroundStyle(theme.dim) }
            // Nothing of the header's controls lies where an active fold crosses it.
            if let gap = headerGap { Color.clear.frame(width: max(gap.upperBound - gap.lowerBound, 0)) }
            Spacer(minLength: 2)
            if wide, let word {
                // The word at the end, where there is room; the mark at the start says it anyway.
                Text(word.uppercased()).font(Term.ui(11, bold: true))
                    .foregroundStyle(hot ? theme.bright : theme.ink).lineLimit(1).fixedSize()
                    .accessibilityLabel(word)
            }
            if !size.isEmpty, wide || held != .none {
                Text(held == .none ? size : (wide ? "\(size) \(held.words)" : "held")).font(Term.ui(10))
                    .foregroundStyle(held == .none ? theme.dim : theme.alert).lineLimit(1).fixedSize()
                    .accessibilityLabel("Size \(size)\(held == .none ? "" : ", \(held.words)")")
            }
            if pane?.writable == true && host?.later == true {
                HeaderButton(glyph: "_", name: "Later") { model.later(state.key, on: true) }
            }
            if !alone { HeaderButton(glyph: "×", name: "Close tile") { model.closeTile(state.key) } }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 30)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.focus(state.key); model.zoom() }
        .onTapGesture { model.focus(state.key) }
        .contextMenu { if let pane { PaneMenu(pane: pane, model: model) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(pane?.tab ?? "pane") header")
        .accessibilityValue(word ?? "quiet")
        .accessibilityIdentifier("header.\(state.address)")
    }
}

/// A small control in a tile's header: drawn small, pressed anywhere in 44 pt.
private struct HeaderButton: View {
    let glyph: String
    let name: String
    let action: () -> Void
    @Environment(\.theme) private var theme
    var body: some View {
        Button(action: action) {
            Text(glyph).font(Term.ui(14, bold: true)).foregroundStyle(theme.ink)
                .frame(width: 26, height: 26)
                .overlay(Rectangle().stroke(theme.rule, lineWidth: 1))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: 30, height: 30)
        .accessibilityLabel(name)
    }
}

/// A question's fixed answers, in the tile that asks. Where the row has room it reads as the
/// question and then its answers. In a tile too narrow for both (two tiles on a folded iPhone
/// Duo, or beside the list on an open one) the answers come first and the question's text
/// after them, the row scrolling sideways: the answers are what the row is for, and the text
/// used to push them out of sight.
struct ChoiceRow: View {
    let key: String
    let attention: Attention
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        ViewThatFits(in: .horizontal) {
            // Seven points above and below: an answer is drawn 30 pt tall and pressed in 44, and
            // with less its target ran into the body's first row (seen in a wide tile, 2 pt).
            HStack(spacing: 8) { mark; text; answers }
                .padding(.horizontal, 8).padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { mark; answers; text }
                    .padding(.horizontal, 8).padding(.vertical, 7)
            }
        }
        .clipped()
        // Its own height, whatever the tile has: the horizontal scroll view of the narrow form
        // takes any height offered, and in a tile shorter than its rows it took the body's place
        // and lay over its text (the part-folded Duo, 2026-12-09).
        .fixedSize(horizontal: false, vertical: true)
        .background(theme.panel)
        // The row as one place a test can ask about: it stands above the body, never over it.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("choices")
    }

    private var mark: some View { Text("?").font(Term.ui(13, bold: true)).foregroundStyle(theme.bright) }

    @ViewBuilder private var text: some View {
        if !attention.text.isEmpty { Text(attention.text).font(Term.ui(12)).foregroundStyle(theme.ink).lineLimit(1).fixedSize() }
    }

    private var answers: some View {
        ForEach(Input.choices(attention.choices), id: \.self) { c in
            Button("[\(c)]") { model.answer(key, choice: c) }
                .buttonStyle(BracketButtonStyle())
                .accessibilityLabel("Answer \(c)")
                .accessibilityIdentifier("choice.\(c)")
        }
    }
}

/// The add menu as a sheet: `+ pane`, `+ session`, the parked panes, then every other pane.
struct AddSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var naming: (hub: String, host: String)?
    @State private var sessionName = ""

    var body: some View {
        let rows = AddMenu.rows(model.panes, hosts: model.hosts, open: model.view.tiles, minimised: model.parked.map(\.key),
                                focused: model.view.focused, hubName: { model.hubName($0) })
        NavigationStack {
            List {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    switch row {
                    case .newPane(let pane, let reason):
                        Button { model.split(pane); dismiss() } label: { line("+ pane", reason) }.disabled(reason != nil)
                    case .newSession(let hub, let host, let reason):
                        Button { naming = (hub, host) } label: { line("+ session", reason) }.disabled(reason != nil)
                    case .rule:
                        Rectangle().fill(theme.rule).frame(height: 1).listRowInsets(EdgeInsets())
                    case .heading(let text):
                        Text(text).font(Term.ui(12, bold: true)).foregroundStyle(theme.dim)
                    case .item(let pane, let minimised):
                        Button {
                            if minimised { model.wake(pane.key) } else { model.addPane(pane.key) }
                            dismiss()
                        } label: {
                            HStack(spacing: 8) {
                                StatusMark(status: minimised ? .later : model.status(pane), kind: pane.attention?.kind, size: 15)
                                Text(pane.tab).font(Term.ui(14)).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(pane.place).font(Term.ui(11)).foregroundStyle(theme.dim).lineLimit(1).truncationMode(.head)
                            }
                        }
                    }
                }
                .listRowBackground(theme.bg)
                .foregroundStyle(theme.ink)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .navigationTitle("Add a pane")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .alert("New session", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
                TextField("name", text: $sessionName).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Start") {
                    if let n = naming { model.startSession(hub: n.hub, host: n.host, name: sessionName) }
                    sessionName = ""
                    dismiss()
                }
                Button("Cancel", role: .cancel) { sessionName = "" }
            }
        }
        .presentationBackground(theme.bg)
    }

    private func line(_ text: String, _ reason: String?) -> some View {
        HStack {
            Text(text).font(Term.ui(14, bold: true))
            Spacer()
            if let reason { Text(reason).font(Term.ui(11)).foregroundStyle(theme.dim) }
        }
    }
}
