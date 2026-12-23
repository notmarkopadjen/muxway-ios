import MuxwayClient
import MuxwayProtocol
import SwiftUI

/// *Panes*: the list, and the pane view. One split view on both displays. In compact width it is
/// collapsed: the list, and a pushed pane view. In regular width the app lays the two side by
/// side itself, inside the split view's detail column, and the split view's own sidebar is put
/// away: left to itself the split view lays its sidebar OVER a full-width detail where the
/// window is regular but narrow (iPhone Duo open and upright, 669 pt; `.balanced` changes
/// nothing there, seen on iOS 27.3), so the first of two tiles lay under the list, and it
/// hides the sidebar when the device is turned upright, with its bar hidden and nothing to
/// bring the list back.
struct PanesSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var h
    @State private var columns: NavigationSplitViewVisibility = .all
    /// Set while the sidebar is being put away again: one write per change of the split view's.
    @State private var putting = false

    /// The list's width and the gap after it, in the row that `g` measures.
    private static func row(_ g: GeometryProxy) -> (list: CGFloat, gap: CGFloat) {
        let fold = PaneScreen.fold(g, vertical: true)
        let b = TileLayout.beside(width: Double(g.size.width), fold: fold)
        return (CGFloat(b.list), CGFloat(b.gap))
    }

    /// The split view's columns. A swipe from the edge would bring the system's sidebar over the
    /// pane: in regular width it is put away again. (Not taken as the way back from full screen:
    /// the split view changes its columns by itself when the device is turned, and the list came
    /// back over a split with it. The pane view's own edge strip is that way back.) The split
    /// view's own write is taken where it is made, in this binding, and put right after the
    /// split view's update, once: observed with an onChange and written back there, the split
    /// view set its columns again in the same frame ("onChange(of: NavigationSplitViewVisibility)
    /// action tried to update multiple times per frame", the owner's device, 2026-12-08; once
    /// more on the open Duo with the write-back deferred, so nothing observes the value now).
    private var visibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { columns },
            set: { now in
                if columns != now { columns = now }
                guard h == .regular, now != .detailOnly, !putting else { return }
                putting = true
                Task { @MainActor in
                    putting = false
                    if h == .regular && columns != .detailOnly { columns = .detailOnly }
                }
            })
    }

    var body: some View {
        @Bindable var model = model
        NavigationSplitView(columnVisibility: visibility) {
            Group { if h == .regular { Color.clear } else { PaneListView() } }
                // The system's sidebar button is never wanted: the list is the app's to show. Left
                // in, it stood as a round button on a row of its own above the list after the
                // device was opened from the outer display (the owner's device, 2026-12-08).
                .toolbar(removing: .sidebarToggle)
        } detail: {
            // The pane view keeps its place in this row in both widths, so it stays the same
            // view, with its state, when the device is opened or closed.
            GeometryReader { g in
                // Part-folded with the fold upright, the list ends at the fold and the pane view
                // begins after it, as the system's own sidebar did.
                let beside = PanesSection.row(g)
                HStack(spacing: 0) {
                    // Full screen (a split, or the owner's toggle): the list is put away and the
                    // pane view has the whole width.
                    if h == .regular && !model.fullScreen {
                        PaneListView().frame(width: beside.list)
                        Rectangle().fill(beside.gap > 1 ? theme.bg : theme.rule).frame(width: beside.gap)
                    }
                    if model.view.tiles.isEmpty {
                        EmptyDetail()
                    } else {
                        PaneScreen()
                    }
                }
            }
            // The detail column's own bar too: hidden here, where the column is made, so the
            // system has no row to stand its sidebar button in while the screens inside it are
            // still coming in.
            .toolbar(removing: .sidebarToggle)
            .toolbar(.hidden, for: .navigationBar)
        }
        .onChange(of: h, initial: true) { _, now in
            model.regularWidth = now == .regular
            let want: NavigationSplitViewVisibility = now == .regular ? .detailOnly : .all
            if columns != want { columns = want }
        }
    }
}

private struct EmptyDetail: View {
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(spacing: 10) {
            PixelText(text: "NO PANE", px: 3, color: theme.dim)
            Text("pick a pane in the list").font(Term.ui(13)).foregroundStyle(theme.dim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bg)
        .appBar("empty", title: "PANES", active: false)
    }
}

/// The pane list: every hub's hosts and their panes, the desk row, and the parked panes last.
struct PaneListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var h
    @State private var picking = false
    @State private var filter = ""
    @State private var searching = false
    @State private var naming: (hub: String, host: String)?
    @State private var sessionName = ""

    /// The list's selection is the pane view's state: a pane selected is the view in front.
    private var selection: Binding<String?> {
        Binding(
            get: { model.viewOpen && !picking ? (model.view.focused.isEmpty ? nil : model.view.focused) : nil },
            set: { key in
                guard let key else { model.back(); return }
                if key.hasPrefix("desk ") { model.openDesk(String(key.dropFirst(5))); return }
                if picking { model.togglePicked(key) } else { model.openPane(key) }
            })
    }

    /// Whether the bar is the list's: in compact width while no pane is pushed over it, in
    /// regular width while no pane stands beside it (then the bar is the pane's, and the list's
    /// own actions are a row at its top).
    private var listInFront: Bool {
        model.section == .panes && (h == .compact ? !model.viewOpen : model.view.tiles.isEmpty)
    }

    private func toggleFilter() {
        searching.toggle()
        if !searching { filter = "" }
    }

    private func togglePicking() {
        picking.toggle()
        if !picking { model.clearPicked() }
    }

    /// The filter reads the name, the place and the directory, the whole path.
    private func shown(_ p: Pane) -> Bool { Directories.matches(p, filter: filter) }

    var body: some View {
        let _ = model.tick
        List(selection: selection) {
            if h == .regular && !model.view.tiles.isEmpty {
                HStack(spacing: 8) {
                    Button("[/]") { toggleFilter() }.buttonStyle(BracketButtonStyle(filled: searching, size: 12)).accessibilityLabel("Filter")
                    Button("[[]]") { togglePicking() }.buttonStyle(BracketButtonStyle(filled: picking, size: 12)).accessibilityLabel("Select several")
                    Button("[<>]") { model.refreshList() }.buttonStyle(BracketButtonStyle(size: 12)).accessibilityLabel("Refresh")
                    Spacer(minLength: 0)
                }
                .rowChrome(theme)
            }
            if searching {
                TextField("filter", text: $filter)
                    .font(Term.ui(14)).foregroundStyle(theme.ink)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(8).overlay(Rectangle().stroke(theme.rule, lineWidth: 1))
                    .rowChrome(theme)
                    .accessibilityIdentifier("list.filter")
            }
            ForEach(model.conns) { c in
                hubRows(c)
            }
            let parked = model.parked.filter(shown)
            if !parked.isEmpty {
                Section {
                    ForEach(parked) { p in ParkedRow(pane: p).tag(Optional(p.key)) }
                } header: {
                    RuleHeading(title: "later").padding(.top, 6)
                }
            }
            if model.conns.isEmpty {
                Text("no hub yet: add one under Settings").font(Term.ui(13)).foregroundStyle(theme.dim).rowChrome(theme)
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(0)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .background(theme.bg)
        .refreshable { await model.listAll() }
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if picking {
                HStack(spacing: 8) {
                    Button("[open \(model.picked.count) side by side]") { picking = false; model.openPicked() }
                        .buttonStyle(BracketButtonStyle(filled: true))
                        .disabled(model.picked.isEmpty)
                        .accessibilityIdentifier("list.openPicked")
                    Button("[cancel]") { picking = false; model.clearPicked() }.buttonStyle(BracketButtonStyle())
                }
                .padding(8).frame(maxWidth: .infinity).background(theme.bg)
            }
        }
        .alert("New session", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("name", text: $sessionName).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Start") {
                if let n = naming { model.startSession(hub: n.hub, host: n.host, name: sessionName) }
                sessionName = ""
            }
            Button("Cancel", role: .cancel) { sessionName = "" }
        } message: {
            Text("a-z, 0-9, - and _, on \(naming?.host ?? "")")
        }
        .appBar("list", title: "PANES", signature: "\(picking) \(searching)", active: listInFront, actions: {
            [
                BarAction(id: "filter", title: "Filter", glyph: "/", icon: .filter, value: searching ? "on" : "off") { toggleFilter() },
                BarAction(id: "select", title: "Select several", glyph: "[]", icon: .select, value: picking ? "on" : "off") { togglePicking() },
                BarAction(id: "refresh", title: "Refresh", glyph: "<>", icon: .refresh) { model.refreshList() },
            ]
        })
    }

    @ViewBuilder
    private func hubRows(_ c: Conn) -> some View {
        let several = model.conns.count > 1
        if several || c.listError != nil || model.hasDesk(c.id) {
            Section {
                if let e = c.listError {
                    Text("! \(e)").font(Term.ui(12)).foregroundStyle(theme.alert).rowChrome(theme)
                        .accessibilityIdentifier("list.error")
                }
                if model.hasDesk(c.id) {
                    DeskRow(words: Desks.words(c.desk)).tag(Optional("desk \(c.id)"))
                }
            } header: {
                if several { Text("== \(c.name) ==").font(Term.ui(12, bold: true)).foregroundStyle(theme.dim).padding(.top, 8) }
            }
        }
        let groups = model.groups
        ForEach(c.hosts, id: \.name) { host in
            let listed = c.panes.filter { $0.host == host.name && !$0.later }
            let rows = Groups.pullTogether(listed.filter(shown), groups: groups, key: { $0.key })
            // The host's directories stand in one column, whatever the filter leaves of them.
            let column = Directories.column(listed.map(\.cwd))
            Section {
                if !host.online {
                    Text("offline").font(Term.ui(12)).foregroundStyle(theme.dim).rowChrome(theme)
                }
                ForEach(rows) { p in
                    PaneRow(pane: p, status: model.status(p), selected: model.viewOpen && model.view.focused == p.key,
                            shown: model.viewOpen && model.view.tiles.contains(p.key),
                            picked: picking ? model.picked.contains(p.key) : nil, group: groups[p.key], colour: model.colour(of: p), column: column,
                            age: model.ago(p.attention?.at ?? p.activity))
                        .tag(Optional(p.key))
                        .contextMenu { PaneMenu(pane: p, model: model) }
                        .swipeActions(edge: .trailing) {
                            if p.writable && host.later { Button("Later") { model.later(p.key, on: true) } }
                        }
                }
                if host.online, let last = rows.last(where: \.writable) {
                    Button("+ pane") { model.split(last) }
                        .font(Term.ui(12)).foregroundStyle(theme.dim)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .rowChrome(theme)
                        .accessibilityIdentifier("list.newPane.\(host.name)")
                }
            } header: {
                HStack(spacing: 4) {
                    RuleHeading(title: host.name)
                    if host.online && host.sessions {
                        Button("[+ session]") { naming = (c.id, host.name) }
                            .buttonStyle(BracketButtonStyle(size: 11))
                            .accessibilityLabel("New session on \(host.name)")
                    }
                }
                .padding(.top, 6)
            }
        }
    }
}

extension View {
    /// A list row without the system's chrome: the theme's ground, no separator, tight insets.
    func rowChrome(_ theme: Theme) -> some View {
        self.listRowInsets(EdgeInsets(top: 3, leading: 10, bottom: 3, trailing: 10))
            .listRowSeparator(.hidden)
            .listRowBackground(theme.bg)
    }
}

/// One pane of the list: the lens's glyph, the name, the state's word and how long; under them
/// the directory's mark and the directory, both in the directory's colour, and the place. The
/// list is not grouped by directory: every row says its own (the core's guideline, §1.3).
struct PaneRow: View {
    let pane: Pane
    let status: Lens.Status
    /// The focused tile's pane: inverted.
    let selected: Bool
    /// Shown in a tile: a thick frame and no inversion, so the focused one stays the only inverted row.
    var shown = false
    /// Non-nil while rows are picked: whether this one is.
    let picked: Bool?
    let group: Int?
    let colour: String?
    /// The width of the host's directory column, in characters; 0 where no pane of it has one.
    var column = 0
    let age: String
    @Environment(\.theme) private var theme

    var body: some View {
        let hot = status == .waiting
        let fg = selected ? theme.bg : theme.ink
        let dim = selected ? theme.bg : theme.dim
        let word = Lens.word(status, pane.attention?.kind) ?? "quiet"
        let d = Lens.describe(pane)
        HStack(alignment: .top, spacing: 8) {
            if let picked {
                Text(picked ? "[x]" : "[ ]").font(Term.ui(14, bold: true)).foregroundStyle(fg).accessibilityHidden(true)
            }
            // The state's mark, as on the web: animated while it works, glowing while it waits.
            StatusMark(status: status, kind: pane.attention?.kind, size: 18, inverted: selected)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 0) {
                    if d.claude { ClaudeMark().fill(selected ? theme.bg : theme.claude).frame(width: 11, height: 11).padding(.trailing, 5) }
                    Text(d.name).font(Term.ui(14, bold: true)).foregroundStyle(hot && !selected ? theme.bright : fg).lineLimit(1)
                    if !d.status.isEmpty { Text("  \(d.status)").font(Term.ui(14)).lineLimit(1) }
                    if let mail = pane.mail { Text("  ✉ \(mail.unread)").font(Term.ui(12, bold: true)).foregroundStyle(selected ? theme.bg : theme.talk) }
                    Spacer(minLength: 4)
                    Text(word.uppercased()).font(Term.ui(11, bold: true))
                        .foregroundStyle(hot && !selected ? theme.bright : fg)
                }
                HStack(spacing: 0) {
                    if pane.cwd != nil {
                        Text("▌ ").foregroundStyle(selected ? theme.bg : DirColour.color(colour, theme) ?? theme.ink)
                        Text("\(Directories.cell(pane.cwd, width: column))  ").font(Term.ui(11, bold: true))
                            .foregroundStyle(selected ? theme.bg : DirColour.ink(colour, theme) ?? theme.ink)
                    } else {
                        // No directory: a faint bar, and the column left empty so the places line up.
                        Text("│ ").foregroundStyle(selected ? theme.bg : theme.rule)
                        if column > 0 { Text("\(Directories.cell(nil, width: column))  ").font(Term.ui(11, bold: true)) }
                    }
                    Text(pane.place).foregroundStyle(dim).lineLimit(1).truncationMode(.head)
                    // Kept on one line: the place gives way (cut at its head), never these words.
                    if !pane.writable { Text(" · read only").foregroundStyle(dim).lineLimit(1).fixedSize() }
                    Spacer(minLength: 4)
                    Text(age).foregroundStyle(dim)
                }
                .font(Term.ui(11))
            }
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .frame(minHeight: 44)
        .background(selected ? theme.ink : theme.bg)
        .overlay(Rectangle().stroke(hot ? theme.bright : (shown ? theme.ink : theme.rule), lineWidth: shown && !selected ? 3 : 1))
        // Panes that talked lately share a rule in the talk hue at the leading edge.
        .overlay(alignment: .leading) { if group != nil { Rectangle().fill(theme.talk).frame(width: 3) } }
        .rowChrome(theme)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(d.name)\(d.status.isEmpty ? "" : ", \(d.status)")\(pane.cwd.map { ", in \(Directories.short($0))" } ?? ""), \(pane.place)")
        .accessibilityValue("\(word)\(age.isEmpty ? "" : ", \(age)")\(pane.writable ? "" : ", read only")\(picked == true ? ", picked" : "")\(shown && !selected ? ", open in a tile" : "")")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : [.isButton])
        .accessibilityIdentifier("pane.\(pane.address)")
        .debugFrame("frame.pane.\(pane.address)")
    }
}

private struct ParkedRow: View {
    let pane: Pane
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 8) {
            StatusMark(status: .later, kind: nil, size: 16)
            Text("\(pane.host) \(pane.tab)").font(Term.ui(13)).lineLimit(1)
            Spacer(minLength: 4)
            Text(model.ago(pane.laterAt)).font(Term.ui(12))
        }
        .foregroundStyle(theme.dim)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .frame(minHeight: 44)
        .overlay(Rectangle().stroke(theme.rule, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
        .rowChrome(theme)
        .swipeActions(edge: .trailing) { Button("Wake") { model.wake(pane.key) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pane.tab) on \(pane.host)")
        .accessibilityValue("later, \(model.ago(pane.laterAt))")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("parked.\(pane.address)")
        .debugFrame("frame.parked.\(pane.address)")
    }
}

private struct DeskRow: View {
    let words: String
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 8) {
            Text("[▦]").font(Term.ui(13, bold: true)).accessibilityHidden(true)
            Text("desk · \(words)").font(Term.ui(13)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .frame(minHeight: 44)
        .overlay(Rectangle().stroke(theme.rule, lineWidth: 1))
        .rowChrome(theme)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Desk, \(words)")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("desk")
    }
}

/// The directory's colour: one of the guideline's twelve, in the theme's set.
enum DirColour {
    static func color(_ name: String?, _ theme: Theme) -> Color? {
        guard let rgb = Colours.rgb(name, paper: !theme.tokens.dark) else { return nil }
        return Color(hex: UInt32(truncatingIfNeeded: rgb))
    }

    /// The ink the directory's path is written in: its hue where that meets 4.5:1 on the
    /// theme's ground, else the theme's ink (`ThemeTokens.directoryInk`).
    static func ink(_ name: String?, _ theme: Theme) -> Color? {
        theme.tokens.directoryInk(name).map { Color(hex: $0) }
    }
}

/// Claude Code's mark, drawn: an eight-pointed spark.
struct ClaudeMark: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY), r = min(rect.width, rect.height) / 2
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4
            let tip = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
            let l = CGPoint(x: c.x + cos(a - 0.22) * r * 0.25, y: c.y + sin(a - 0.22) * r * 0.25)
            let rr = CGPoint(x: c.x + cos(a + 0.22) * r * 0.25, y: c.y + sin(a + 0.22) * r * 0.25)
            p.move(to: l); p.addLine(to: tip); p.addLine(to: rr); p.closeSubpath()
        }
        p.addEllipse(in: CGRect(x: c.x - r * 0.28, y: c.y - r * 0.28, width: r * 0.56, height: r * 0.56))
        return p
    }
}

/// The pane's menu, wherever a pane is held: a row, a tab, a tile's header.
struct PaneMenu: View {
    let pane: Pane
    /// Handed in: a menu is presented outside the view that holds the environment.
    let model: AppModel
    var body: some View {
        let host = model.host(of: pane.key)
        Button("Open") { model.openPane(pane.key) }
        // Beside another pane only where there is room for two: in compact width (iPhone Duo
        // folded, any iPhone upright) a second tile came and went at once.
        if model.regularWidth {
            Button("Open beside") { model.addPane(pane.key) }
            ForEach(Beside.partners(pane, panes: model.panes)) { partner in
                Button("Beside \(partner.tab)") { model.openBeside(pane.key, partner: partner.key) }
            }
        }
        if pane.writable && host?.later == true {
            Button(pane.later ? "Wake" : "Later") { pane.later ? model.wake(pane.key) : model.later(pane.key, on: true) }
        }
        if host?.mail == true { Button("Mail") { model.sheet = .mail(pane.key) } }
        if pane.writable && host?.rename == true { Button("Rename") { model.sheet = .name(pane.key) } }
        if pane.writable && model.conn(pane.hub)?.sharing == true { Button("Share") { model.sheet = .share(pane.key) } }
    }
}
