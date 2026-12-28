import MuxwayClient
import SwiftUI
import UIKit

// Look D2: the app draws its bars; the system says where they stand.
//
// TabView and the navigation containers stay, for structure, state and the back swipe; only
// their bars are hidden. Each screen puts a probe behind its content that reports the edge the
// system stands its own bars on (`toolbarVerticalEdge`) and the room it left beside the
// content. The app's bars follow that: one column at that side, or a row at the bottom.

/// One action of the screen in front, for the app's bar.
struct BarAction: Identifiable {
    let id: String
    /// What VoiceOver says and the overflow menu shows.
    let title: String
    let glyph: String
    /// The cell's picture; the glyph stays for the overflow menu's order and the tests.
    var icon: PixelIcon?
    var value: String = ""
    var destructive = false
    var disabled = false
    /// A toggle's state: drawn inverted while on, and spoken as a switch that is on or off.
    var on: Bool?
    /// Never a cell of the bar: a row of the three dots' menu alone, however much room the bar has.
    var menuOnly = false
    let run: () -> Void
}

/// What one screen's probe reports: the edge the system stands its bars on, and the screen's
/// frame in whole points (nil until it is measured).
struct ProbeValue: Equatable {
    var edge: HorizontalEdge?
    var frame: CGRect?
}

@MainActor
final class ChromeState: ObservableObject {
    @Published var title = ""
    @Published var actions: [BarAction] = []
    /// Set while the screen in front can go back; the bar's `<` runs it.
    @Published var back: (() -> Void)?
    /// What each visible screen reports. Not published: the bars are laid out from what is
    /// derived from it below, and only a change of that is published. A screen's frame moves
    /// when the bars do (the top bar loses its cells to the side column), and with every probe
    /// published that was a layout feedback loop: "onChange(of: ProbeValue) action tried to
    /// update multiple times per frame" (the owner's device, 2026-12-08).
    private var probes: [String: ProbeValue] = [:]
    /// The edge the system stands its bars on; nil where they are horizontal.
    @Published private(set) var edge: HorizontalEdge?
    /// The room the screens leave beside them, in whole points.
    @Published private(set) var contentMaxX: CGFloat = 0
    @Published private(set) var contentMinX: CGFloat = 0

    /// The window's edges as the system reports them (`EdgeProbe`).
    @Published var edges = WindowEdges()
    /// Where the bars stand: the edge the screens report, and with none reported the side the
    /// window itself keeps free. The reports alone were not enough: on the owner's folded Duo
    /// no screen's report was left, the bars fell back to rows, and the system's column on the
    /// right stood empty beside them (2026-12-28).
    var side: HorizontalEdge? { edge ?? edges.side }
    /// Whether the system's keyboard is up: the content then ends at the keyboard, not at a corner.
    @Published var keyboard = false
    /// Direct typing: the keyboard's presses go straight to the focused pane (`DirectTyping`).
    @Published var direct = false

    func probe(_ name: String, edge: HorizontalEdge?) {
        var v = probes[name] ?? ProbeValue()
        guard v.edge != edge || probes[name] == nil else { return }
        v.edge = edge
        probes[name] = v
        settle()
    }

    func probe(_ name: String, frame: CGRect) {
        var v = probes[name] ?? ProbeValue()
        guard v.frame != frame else { return }
        v.frame = frame
        probes[name] = v
        settle()
    }

    func gone(_ name: String) {
        guard probes.removeValue(forKey: name) != nil else { return }
        settle()
    }

    /// A frame in whole points: a fraction of a point in a transition moves no bar.
    static func whole(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX.rounded(), y: r.minY.rounded(), width: r.width.rounded(), height: r.height.rounded())
    }

    /// The derived values, each written only when it changed.
    private func settle() {
        let e = probes.keys.sorted().compactMap { probes[$0]?.edge }.first
        let frames = probes.values.compactMap(\.frame)
        let maxX = frames.map(\.maxX).max() ?? 0, minX = frames.map(\.minX).min() ?? 0
        if edge != e { edge = e }
        if contentMaxX != maxX { contentMaxX = maxX }
        if contentMinX != minX { contentMinX = minX }
    }

    func setKeyboard(_ up: Bool) { if keyboard != up { keyboard = up } }
    func setEdges(_ e: WindowEdges) { if edges != e { edges = e } }
}

/// The window's edges: its safe area, and the same with the display's rounded corners taken in
/// (`UIView.LayoutRegion.safeArea(cornerAdaptation:)`). `across` moves a row along the top or the
/// bottom edge in from the corners at its ends; `down` moves a column along a side in from the
/// corners above and below it. The safe area alone leaves the corners in: on iPhone Duo's inner
/// display in landscape it is nothing at the top and the leading side, and the app's title and
/// the list's last rows lay under the corners there (seen on the owner's device, 2026-12-07).
struct WindowEdges: Equatable {
    var size: CGSize = .zero
    var safe = UIEdgeInsets.zero
    var across = UIEdgeInsets.zero
    var down = UIEdgeInsets.zero

    /// What a row along the top or bottom edge needs beyond the safe area, at its leading and
    /// trailing ends (left and right: the app is laid out left to right).
    var rowLeading: CGFloat { max(across.left - safe.left, 0) }
    var rowTrailing: CGFloat { max(across.right - safe.right, 0) }
    /// What content that runs down to the bottom edge at a side needs beyond the safe area.
    var columnBottom: CGFloat { max(down.bottom - safe.bottom, 0) }
    /// The side the window keeps free for a column of bars: a safe area at one side alone, wide
    /// enough for a cell (iPhone Duo's outer display, and its inner one in landscape: 84 pt at
    /// the right, none at the left). An ordinary iPhone in landscape has the same at both sides
    /// and no column.
    var side: HorizontalEdge? {
        if safe.right >= 56 && safe.left == 0 { return .trailing }
        if safe.left >= 56 && safe.right == 0 { return .leading }
        return nil
    }

    /// For the UI tests (`debug.edges`): `window WxH; safe t,l,b,r; across …; down …`.
    var described: String {
        func i(_ e: UIEdgeInsets) -> String { "\(Int(e.top)),\(Int(e.left)),\(Int(e.bottom)),\(Int(e.right))" }
        return "window \(Int(size.width))x\(Int(size.height)); safe \(i(safe)); across \(i(across)); down \(i(down))"
    }
}

/// Reads the window's edges from UIKit whenever its size or safe area changes, and hands them on.
struct EdgeProbe: UIViewRepresentable {
    let report: (WindowEdges) -> Void
    let keyboard: (Bool) -> Void

    func makeUIView(context: Context) -> Probe {
        let v = Probe()
        v.isUserInteractionEnabled = false
        v.isAccessibilityElement = false
        update(v)
        NotificationCenter.default.addObserver(v, selector: #selector(Probe.keyboardShown), name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(v, selector: #selector(Probe.keyboardHidden), name: UIResponder.keyboardWillHideNotification, object: nil)
        return v
    }

    func updateUIView(_ v: Probe, context: Context) { update(v) }

    private func update(_ v: Probe) {
        v.report = report
        v.keyboard = keyboard
    }

    final class Probe: UIView {
        var report: (WindowEdges) -> Void = { _ in }
        var keyboard: (Bool) -> Void = { _ in }
        private var last: WindowEdges?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let w = window { SwipeDownToDismiss.shared.attach(to: w) }
            measure()
        }
        override func layoutSubviews() { super.layoutSubviews(); measure() }
        override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); measure() }

        @objc func keyboardShown() { keyboard(true) }
        @objc func keyboardHidden() { keyboard(false) }

        private func measure() {
            guard let w = window else { return }
            let e = WindowEdges(size: w.bounds.size, safe: w.safeAreaInsets,
                                across: w.edgeInsets(for: .safeArea(cornerAdaptation: .horizontal)),
                                down: w.edgeInsets(for: .safeArea(cornerAdaptation: .vertical)))
            guard e != last else { return }
            last = e
            // After this layout pass, not inside it: the bars are laid out from it.
            DispatchQueue.main.async { [report] in report(e) }
        }
    }
}

/// Sits behind a screen's content and reports to the app's bar: the edge when it changes, and
/// the frame in whole points when that changes (`onGeometryChange`, not an `onChange` of a
/// value read in a GeometryReader: the bars' layout moves the frame it reads).
struct BarProbe: View {
    let name: String
    @EnvironmentObject private var chrome: ChromeState
    @Environment(\.toolbarVerticalEdge) private var edge
    /// This probe's own, among the copies of one screen: while the device folds or opens, or a
    /// pane is pushed, SwiftUI holds an old copy of a screen and a new one for a moment. Keyed
    /// by the screen's name alone, the old copy's `gone` came after the new copy's report and
    /// took it away; with no report of an edge left the bars fell back to rows, and stayed so,
    /// since a probe reports again only when its edge changes (the owner's folded Duo,
    /// 2026-12-08: a row at the top and the sections along the bottom).
    @State private var instance = UUID().uuidString
    private var key: String { "\(name) \(instance)" }

    var body: some View {
        // The edge is reported from here, where the environment's change brings this body again,
        // and after the update, not inside it. Nothing observes the value: an onChange of the
        // edge ran twice in one frame while the open Duo turned ("onChange(of: Optional<
        // HorizontalEdge>) action tried to update multiple times per frame", 2026-12-08), and a
        // `task(id:)` is an onChange underneath and said the same (the open Duo, 2026-12-10,
        // issue #19). `ChromeState.probe` takes the same edge twice as nothing.
        let _ = report(edge)
        Color.clear
            .onGeometryChange(for: CGRect.self) { p in ChromeState.whole(p.frame(in: .global)) } action: { f in
                chrome.probe(key, frame: f)
            }
            .onDisappear { shown.on = false; chrome.gone(key) }
            .onAppear { shown.on = true; report(edge) }
    }

    /// Whether this copy is on the screen. Not a view's state: written without asking for another
    /// update. A copy that is not shown reports nothing, so none is left behind by one that went.
    @MainActor private final class Shown { var on = false }
    @State private var shown = Shown()

    private func report(_ edge: HorizontalEdge?) {
        // `-uitestNoEdge YES` (a debug build): no screen reports its edge, as on the owner's
        // device when the reports were lost; the bars then stand by the window's own side.
        let edge = DebugRegions.noEdge ? nil : edge
        let key = key, chrome = chrome, shown = shown
        Task { @MainActor in if shown.on { chrome.probe(key, edge: edge) } }
    }
}

/// Hides the system's bars for a screen, probes where they would stand, and hands the screen's
/// title and actions to the app's bar while the screen is the one in front.
struct AppBar: ViewModifier {
    let name: String
    let title: String
    /// Changes whenever the actions do: closures cannot be compared.
    let signature: String
    let active: Bool
    let back: (() -> Void)?
    let actions: () -> [BarAction]
    @EnvironmentObject private var chrome: ChromeState

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .tabBar)
            .toolbar(.hidden, for: .navigationBar)
            .background { BarProbe(name: name) }
            .background { BackSwipe().frame(width: 0, height: 0).accessibilityHidden(true) }
            .onAppear { push() }
            .onChange(of: active) { _, _ in push() }
            .onChange(of: back != nil) { _, _ in push() }
            .onChange(of: title) { _, _ in push() }
            .onChange(of: signature) { _, _ in push() }
    }

    private func push() {
        guard active else { return }
        chrome.title = title
        chrome.actions = actions()
        chrome.back = back
    }
}

extension View {
    func appBar(_ name: String, title: String, signature: String = "", active: Bool = true, back: (() -> Void)? = nil,
                actions: @escaping () -> [BarAction] = { [] }) -> some View {
        modifier(AppBar(name: name, title: title, signature: signature, active: active, back: back, actions: actions))
    }
}

/// Keeps the back swipe from the edge. UIKit switches the navigation controller's pop gesture
/// off with its bar; the gesture itself is still there, and takes a delegate that says when it
/// may begin. This sits in a screen, finds the navigation controller that holds it, and lets
/// the gesture begin whenever there is something to go back to.
struct BackSwipe: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Finder { Finder() }
    func updateUIViewController(_ controller: Finder, context: Context) { controller.attach() }

    final class Finder: UIViewController, UIGestureRecognizerDelegate {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            attach()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attach()
        }

        func attach() {
            guard let pop = navigationController?.interactivePopGestureRecognizer else { return }
            pop.delegate = self
            pop.isEnabled = true
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}

/// A bar cell's pressed state: inverted, as a selected one is.
private struct BarCellStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let on = selected != configuration.isPressed
        let ink = enabled ? theme.ink : theme.dim
        configuration.label
            .foregroundStyle(on ? theme.bg : ink)
            .background(Rectangle().fill(on ? ink : theme.bg))
            .overlay(Rectangle().stroke(ink, lineWidth: 1))
    }
}

/// One square cell of the app's bar: a text glyph, a caps label under a section's glyph, the
/// selected one inverted, a count as `[2]`. Never under 44 pt either way.
struct BarCell: View {
    let glyph: String
    var icon: PixelIcon?
    var label: String?
    /// The accessibility label.
    let name: String
    var value: String = ""
    var selected = false
    var badge: Int?
    var badgeWord = "waiting"
    var width: CGFloat?
    var height: CGFloat = 46
    var isTab = false
    /// A switch: its value says on or off, and it is not called selected.
    var isToggle = false
    let action: () -> Void
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .body) private var glyphSize: CGFloat = 15
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 8

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                if let icon {
                    // Two points a pixel at the default size, growing with Dynamic Type to three.
                    PixelIconView(icon: icon, px: min(max((glyphSize / 7.5).rounded(), 2), 3))
                } else {
                    Text(glyph).font(.custom(Term.uiBold, fixedSize: min(glyphSize, 24)))
                }
                if let label {
                    Text(label.uppercased()).font(.custom(Term.uiBold, fixedSize: min(labelSize, 13))).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(minWidth: 44, maxWidth: width == nil ? .infinity : nil, minHeight: max(height, 44))
            .frame(width: width)
            .contentShape(Rectangle())
        }
        .buttonStyle(BarCellStyle(selected: selected))
        .overlay(alignment: .topTrailing) {
            if let badge, badge > 0 {
                Text("[\(badge)]").font(.custom(Term.uiBold, fixedSize: 10))
                    .foregroundStyle(theme.bright).background(theme.bg)
                    .padding(.top, 3).padding(.trailing, 3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(name)
        .accessibilityValue(badge.map { $0 > 0 ? "\($0) \(badgeWord)" : value } ?? value)
        .accessibilityAddTraits(selected && !isToggle ? [.isSelected] : [])
        .accessibilityAddTraits(isToggle ? [.isToggle] : [])
        .accessibilityAddTraits(isTab ? [.isTabBar] : [])
        .accessibilityIdentifier("bar.\(name)")
    }
}

/// A section of the app, for the section bar.
struct SectionCell: Identifiable, Equatable {
    let id: AppSection
    let name: String
    /// The caps label in the side column, where four letters fit.
    let short: String
    let glyph: String
    var icon: PixelIcon?
    var badge: Int?
    var badgeWord = "waiting"
}

/// The root: content, with the app's bars beside or under it.
struct BarsRoot<Content: View>: View {
    @Binding var section: AppSection
    let sections: [SectionCell]
    /// Whether the section bar stands: where a section's own screen is in front, and not while
    /// the pane view has the screen (compact width, or full screen in regular width). The way
    /// to the sections is then back to the list (muxway-ios#60).
    var showSections = true
    @ViewBuilder var content: Content
    @EnvironmentObject private var chrome: ChromeState
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var h

    /// How many actions stand in the bar before the rest go to the overflow menu: one more in
    /// regular width, where the pane view's first is the full-screen toggle.
    private var shownActions: Int { h == .regular ? 4 : 3 }

    /// The actions that stand as cells, and the rest for the three dots' menu, in their order.
    private var split: (shown: [BarAction], rest: [BarAction]) {
        let cells = chrome.actions.filter { !$0.menuOnly }
        let shown = Array(cells.prefix(shownActions)), ids = Set(shown.map(\.id))
        return (shown, chrome.actions.filter { !ids.contains($0.id) })
    }

    var body: some View {
        let vertical = chrome.side != nil
        let edges = chrome.edges
        // The bars are laid out beside the content, not inset over it: the navigation
        // containers do not pass an added safe area down to their screens.
        VStack(spacing: 0) {
            topBar(vertical: vertical, edges)
            content
                // With no bar along the bottom the content would run down to the bottom edge:
                // a list scrolls its rows on under the home indicator and the corners there,
                // where the owner's device cut the last rows (2026-12-07). It ends a little above
                // the bottom's safe area and its corners instead, so it never touches that edge
                // (not while the keyboard is up: the content then ends at the keyboard).
                // The same where the section bar is away and the pane view runs down instead.
                .padding(.bottom, chrome.keyboard ? 0 : (vertical ? edges.columnBottom + 6 : (showSections ? 0 : edges.columnBottom)))
            // Where the system's bars would be horizontal: the section bar at the bottom.
            if !vertical && showSections { bottomBar(edges) }
        }
        // Where the system stands its bars at the side: a column on that edge, in the room the
        // system left beside the content.
        .overlay {
            if vertical {
                GeometryReader { g in sideColumn(g, edges) }.ignoresSafeArea()
            }
        }
        .background(theme.bg.ignoresSafeArea())
        .background {
            EdgeProbe(report: { chrome.setEdges($0) }, keyboard: { chrome.setKeyboard($0) })
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .overlay {
            // For the UI tests alone (`-debugRegions YES`, a debug build): the window's edges as
            // the system reports them, so a test can check that nothing lies under a corner.
            // One point in the corner, not the window: an element over the whole window stood
            // over every other one, and XCUITest found no point of a row or a button that was
            // the element's own to tap ("Computed hit point {-1, -1}", not hittable on the
            // part-folded Duo, 2026-12-09). The value says it all; the frame is not read.
            if DebugRegions.on {
                GeometryReader { g in
                    Color.clear
                        .frame(width: 1, height: 1)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityIdentifier("debug.edges")
                        .accessibilityValue(DebugRegions.edges(g, edges))
                }
                .ignoresSafeArea()
            }
        }
    }

    private func bottomBar(_ edges: WindowEdges) -> some View {
        HStack(spacing: -1) {
            ForEach(sections) { s in
                BarCell(glyph: s.glyph, icon: s.icon, label: s.name, name: s.name, selected: section == s.id, badge: s.badge,
                        badgeWord: s.badgeWord, isTab: true) { section = s.id }
            }
        }
        .padding(.leading, 6 + edges.rowLeading).padding(.trailing, 6 + edges.rowTrailing)
        .padding(.top, 5).padding(.bottom, 2)
        .background(theme.bg.ignoresSafeArea(edges: .bottom))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
    }

    /// The app's own top bar. In a side layout only the title is left up here.
    private func topBar(vertical: Bool, _ edges: WindowEdges) -> some View {
        let (shown, rest) = split
        return HStack(spacing: 6) {
            if !vertical, let back = chrome.back {
                BarCell(glyph: "<", icon: .back, name: "Back", width: 44, action: back)
            }
            // The title gives way to the cells: they are what is pressed.
            FittingPixelText(text: chrome.title).padding(.leading, 4).accessibilityIdentifier("bar.title")
                .layoutPriority(-1)
            Spacer(minLength: 4)
            if !vertical {
                ForEach(shown) { a in cell(a, width: 44) }
                if !rest.isEmpty { overflow(rest, width: 44) }
            }
        }
        // Along the top edge the row keeps clear of the corners at its ends, and of the edge
        // itself where the system leaves nothing above it (no status bar on that edge).
        .padding(.leading, 6 + edges.rowLeading)
        .padding(.trailing, vertical ? max(84, 6 + edges.rowTrailing) : 6 + edges.rowTrailing)
        .padding(.vertical, vertical ? 8 : 4)
        .padding(.top, edges.safe.top < 12 ? 4 : 0)
        .background(theme.bg)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.rule).frame(height: 1) }
    }

    private func cell(_ a: BarAction, width: CGFloat) -> some View {
        BarCell(glyph: a.glyph, icon: a.icon, name: a.title, value: a.on.map { $0 ? "on" : "off" } ?? a.value, selected: a.on == true,
                width: width, height: 44, isToggle: a.on != nil, action: a.run).disabled(a.disabled)
    }

    /// The app's own overflow: a system menu behind a square cell.
    private func overflow(_ rest: [BarAction], width: CGFloat) -> some View {
        Menu {
            ForEach(rest) { a in
                Button(a.title, role: a.destructive ? .destructive : nil, action: a.run).disabled(a.disabled)
            }
        } label: {
            PixelIconView(icon: .more).foregroundStyle(theme.ink)
                .frame(width: width, height: 44)
                .overlay(Rectangle().stroke(theme.ink, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("bar.More")
    }

    private func sideColumn(_ g: GeometryProxy, _ edges: WindowEdges) -> some View {
        let trailing = chrome.side == .trailing
        // The column is the system's own: the reserved region that holds the clock and status
        // on that edge gives its width and where the room below it starts. Without one, the
        // room the system left beside the content; the system starts its own first bar item
        // 172 pt down (measured on the folded iPhone Duo simulator, iOS 27.2).
        let occ = g.reservedRegions(kind: .occlusion, options: .includeInactive)
            .filter { $0.frame.width < g.size.width / 2 && (trailing ? $0.frame.maxX >= g.size.width - 1 : $0.frame.minX <= 1) }
        // The room beside the screens; with no screen measured, the window's own.
        let measured = chrome.contentMaxX > 0
        let room = trailing ? (measured ? g.size.width - chrome.contentMaxX : edges.safe.right) : (measured ? chrome.contentMinX : edges.safe.left)
        let w = occ.map(\.frame.width).max() ?? max(min(room, 96), 56)
        let top = max(occ.map(\.frame.maxY).max() ?? 0, 172)
        let (shown, rest) = split
        return HStack(spacing: 0) {
            if trailing { Spacer(minLength: 0) }
            VStack(spacing: -1) {
                // Two points below the region: the cells overlap by one to share their rules.
                Color.clear.frame(height: top + 2)
                if let back = chrome.back {
                    BarCell(glyph: "<", icon: .back, name: "Back", width: 56, height: 44, action: back).padding(.bottom, 9)
                }
                ForEach(shown) { a in cell(a, width: 56) }
                if !rest.isEmpty { overflow(rest, width: 56) }
                Spacer(minLength: 8)
                if showSections {
                    ForEach(sections) { s in
                        BarCell(glyph: s.glyph, icon: s.icon, label: s.short, name: s.name, selected: section == s.id, badge: s.badge,
                                badgeWord: s.badgeWord, width: 56, height: 44, isTab: true) { section = s.id }
                    }
                }
            }
            .frame(width: w)
            // The column ignores the safe area to stand in the system's own room: its last cell
            // ends above the bottom edge's safe area and the corner below it.
            .padding(.bottom, max(edges.down.bottom, edges.safe.bottom) + 4)
            if !trailing { Spacer(minLength: 0) }
        }
    }
}

extension View {
    /// `-debugFrames YES` alone: an element as large as the view as it is drawn, for the UI
    /// tests. A list reports its row as the whole cell, edge to edge, wider than the row's box.
    /// A switch of its own, for the one test that reads the boxes: the element lies where the
    /// row does, XCUITest then finds no point of the row that is the row's own ("Computed hit
    /// point {-1, -1}"), and a tap on the row failed on the part-folded Duo (issue #19).
    @ViewBuilder func debugFrame(_ id: String) -> some View {
        if DebugRegions.frames {
            background { Color.clear.accessibilityElement().accessibilityLabel(id).accessibilityIdentifier(id) }
        } else {
            self
        }
    }
}

/// `-debugRegions YES` in a debug build: what the system reports, as accessibility values the UI
/// tests read (`debug.regions` on the tiles, `debug.edges` on the window).
enum DebugRegions {
    static let on: Bool = {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "debugRegions")
        #else
        return false
        #endif
    }()

    /// `-uitestNoEdge YES` in a debug build: the screens report no edge (`BarProbe`).
    static let noEdge: Bool = {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "uitestNoEdge")
        #else
        return false
        #endif
    }()

    /// `-debugFrames YES` in a debug build: the drawn boxes of the list's rows (`debugFrame`).
    static let frames: Bool = {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "debugFrames")
        #else
        return false
        #endif
    }()

    /// The window's edges, the corners as SwiftUI reports them, and the occlusion regions, in
    /// the window's points.
    static func edges(_ g: GeometryProxy, _ edges: WindowEdges) -> String {
        let c = g.containerCornerInsets
        func size(_ s: CGSize) -> String { "\(Int(s.width))x\(Int(s.height))" }
        var parts = [edges.described,
                     "corners \(size(c.topLeading)),\(size(c.topTrailing)),\(size(c.bottomLeading)),\(size(c.bottomTrailing))"]
        if let r = g.concentricCornerRadii {
            parts.append("radii \(Int(r.topLeading)),\(Int(r.topTrailing)),\(Int(r.bottomLeading)),\(Int(r.bottomTrailing))")
        }
        for region in g.reservedRegions(kind: .occlusion, options: .includeInactive) {
            let f = region.frame
            parts.append("occlusion \(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height)) \(region.isActive ? "on" : "off")")
        }
        return parts.joined(separator: "; ")
    }
}
