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
    var value: String = ""
    var destructive = false
    var disabled = false
    let run: () -> Void
}

struct ProbeValue: Equatable {
    var edge: HorizontalEdge?
    var frame: CGRect
}

@MainActor
final class ChromeState: ObservableObject {
    @Published var title = ""
    @Published var actions: [BarAction] = []
    /// Set while the screen in front can go back; the bar's `<` runs it.
    @Published var back: (() -> Void)?
    /// What each visible screen reports: the edge the system stands bars on, and its frame.
    @Published var probes: [String: ProbeValue] = [:]

    var edge: HorizontalEdge? { probes.values.compactMap(\.edge).first }
    var contentMaxX: CGFloat { probes.values.map(\.frame.maxX).max() ?? 0 }
    var contentMinX: CGFloat { probes.values.map(\.frame.minX).min() ?? 0 }
}

/// Sits behind a screen's content and reports to the app's bar.
struct BarProbe: View {
    let name: String
    @EnvironmentObject private var chrome: ChromeState
    @Environment(\.toolbarVerticalEdge) private var edge

    var body: some View {
        GeometryReader { p in
            let v = ProbeValue(edge: edge, frame: p.frame(in: .global))
            Color.clear
                .onAppear { chrome.probes[name] = v }
                .onChange(of: v) { _, n in chrome.probes[name] = n }
                .onDisappear { chrome.probes[name] = nil }
        }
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
    let action: () -> Void
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .body) private var glyphSize: CGFloat = 15
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 8

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(glyph).font(.custom(Term.uiBold, fixedSize: min(glyphSize, 24)))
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
        .accessibilityAddTraits(selected ? [.isSelected] : [])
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
    var badge: Int?
    var badgeWord = "waiting"
}

/// The root: content, with the app's bars beside or under it.
struct BarsRoot<Content: View>: View {
    @Binding var section: AppSection
    let sections: [SectionCell]
    @ViewBuilder var content: Content
    @EnvironmentObject private var chrome: ChromeState
    @Environment(\.theme) private var theme

    /// How many actions stand in the bar before the rest go to the overflow menu.
    private let shownActions = 3

    var body: some View {
        let vertical = chrome.edge != nil
        // The bars are laid out beside the content, not inset over it: the navigation
        // containers do not pass an added safe area down to their screens.
        VStack(spacing: 0) {
            topBar(vertical: vertical)
            content
            // Where the system's bars would be horizontal: the section bar at the bottom.
            if !vertical { bottomBar }
        }
        // Where the system stands its bars at the side: a column on that edge, in the room the
        // system left beside the content.
        .overlay {
            if vertical {
                GeometryReader { g in sideColumn(g) }.ignoresSafeArea()
            }
        }
        .background(theme.bg.ignoresSafeArea())
    }

    private var bottomBar: some View {
        HStack(spacing: -1) {
            ForEach(sections) { s in
                BarCell(glyph: s.glyph, label: s.name, name: s.name, selected: section == s.id, badge: s.badge,
                        badgeWord: s.badgeWord, isTab: true) { section = s.id }
            }
        }
        .padding(.horizontal, 6).padding(.top, 5).padding(.bottom, 2)
        .background(theme.bg.ignoresSafeArea(edges: .bottom))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
    }

    /// The app's own top bar. In a side layout only the title is left up here.
    private func topBar(vertical: Bool) -> some View {
        let shown = Array(chrome.actions.prefix(shownActions)), rest = Array(chrome.actions.dropFirst(shownActions))
        return HStack(spacing: 6) {
            if !vertical, let back = chrome.back {
                BarCell(glyph: "<", name: "Back", width: 44, action: back)
            }
            PixelText(text: chrome.title).padding(.leading, 4).accessibilityIdentifier("bar.title")
            Spacer(minLength: 4)
            if !vertical {
                ForEach(shown) { a in cell(a, width: 44) }
                if !rest.isEmpty { overflow(rest, width: 44) }
            }
        }
        .padding(.horizontal, 6).padding(.vertical, vertical ? 8 : 4)
        .padding(.trailing, vertical ? 84 : 0)
        .background(theme.bg)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.rule).frame(height: 1) }
    }

    private func cell(_ a: BarAction, width: CGFloat) -> some View {
        BarCell(glyph: a.glyph, name: a.title, value: a.value, width: width, height: 44, action: a.run).disabled(a.disabled)
    }

    /// The app's own overflow: a system menu behind a square cell.
    private func overflow(_ rest: [BarAction], width: CGFloat) -> some View {
        Menu {
            ForEach(rest) { a in
                Button(a.title, role: a.destructive ? .destructive : nil, action: a.run).disabled(a.disabled)
            }
        } label: {
            Text("..").font(.custom(Term.uiBold, fixedSize: 15)).foregroundStyle(theme.ink)
                .frame(width: width, height: 44)
                .overlay(Rectangle().stroke(theme.ink, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("bar.More")
    }

    private func sideColumn(_ g: GeometryProxy) -> some View {
        let trailing = chrome.edge == .trailing
        // The column is the system's own: the reserved region that holds the clock and status
        // on that edge gives its width and where the room below it starts. Without one, the
        // room the system left beside the content; the system starts its own first bar item
        // 172 pt down (measured on the folded iPhone Duo simulator, iOS 27.2).
        let occ = g.reservedRegions(kind: .occlusion, options: .includeInactive)
            .filter { $0.frame.width < g.size.width / 2 && (trailing ? $0.frame.maxX >= g.size.width - 1 : $0.frame.minX <= 1) }
        let room = trailing ? g.size.width - chrome.contentMaxX : chrome.contentMinX
        let w = occ.map(\.frame.width).max() ?? max(min(room, 96), 56)
        let top = max(occ.map(\.frame.maxY).max() ?? 0, 172)
        let shown = Array(chrome.actions.prefix(shownActions)), rest = Array(chrome.actions.dropFirst(shownActions))
        return HStack(spacing: 0) {
            if trailing { Spacer(minLength: 0) }
            VStack(spacing: -1) {
                Color.clear.frame(height: top)
                if let back = chrome.back {
                    BarCell(glyph: "<", name: "Back", width: 56, height: 44, action: back).padding(.bottom, 9)
                }
                ForEach(shown) { a in cell(a, width: 56) }
                if !rest.isEmpty { overflow(rest, width: 56) }
                Spacer(minLength: 8)
                ForEach(sections) { s in
                    BarCell(glyph: s.glyph, label: s.short, name: s.name, selected: section == s.id, badge: s.badge,
                            badgeWord: s.badgeWord, width: 56, height: 44, isTab: true) { section = s.id }
                }
            }
            .frame(width: w)
            .padding(.bottom, 8)
            if !trailing { Spacer(minLength: 0) }
        }
    }
}
