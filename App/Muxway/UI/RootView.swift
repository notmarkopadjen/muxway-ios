import MuxwayClient
import MuxwayProtocol
import SwiftUI

/// The root: the four sections in a tab view whose own bar is hidden, with the app's bars
/// around it, the theme over everything, the cover in front when it is wanted.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.horizontalSizeClass) private var h
    @StateObject private var chrome = ChromeState()

    private var theme: Theme {
        var t = Theme.named(model.settings.theme)
        t.highContrast = contrast == .increased
        return t
    }

    private var sections: [SectionCell] {
        [
            SectionCell(id: .panes, name: "Panes", short: "Panes", glyph: ">_", icon: .panes),
            SectionCell(id: .inbox, name: "Inbox", short: "Inbox", glyph: "?", icon: .inbox, badge: model.waitingCount, badgeWord: "waiting"),
            SectionCell(id: .mail, name: "Mail", short: "Mail", glyph: "@", icon: .mail, badge: model.unseen, badgeWord: "new"),
            SectionCell(id: .settings, name: "Settings", short: "Set", glyph: "::", icon: .settings),
        ]
    }

    var body: some View {
        @Bindable var model = model
        let theme = theme
        BarsRoot(section: $model.section, sections: sections, showSections: model.sectionBarShown(regular: h == .regular)) {
            TabView(selection: $model.section) {
                Tab(value: AppSection.panes) { PanesSection() } label: { SwiftUI.Label("Panes", systemImage: "rectangle.split.2x1") }
                Tab(value: AppSection.inbox) { InboxSection() } label: { SwiftUI.Label("Inbox", systemImage: "tray.full") }
                Tab(value: AppSection.mail) { MessagesSection() } label: { SwiftUI.Label("Mail", systemImage: "envelope") }
                Tab(value: AppSection.settings) { SettingsSection() } label: { SwiftUI.Label("Settings", systemImage: "gearshape") }
            }
        }
        .overlay(alignment: .top) { NoticeBar() }
        .overlay(alignment: .topLeading) {
            // For the UI tests alone (`-debugRegions YES`, a debug build): whether the hubs are
            // followed now, and which process this is, so a test can leave the app, come back
            // and see the same process follow again.
            if DebugRegions.on {
                Color.clear.frame(width: 1, height: 1)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityIdentifier("debug.follow")
                    .accessibilityValue("\(model.following ? "following" : "stopped"), process \(ProcessInfo.processInfo.processIdentifier)")
            }
        }
        .overlay { if covered { Cover() } }
        .environment(\.theme, theme)
        .environmentObject(chrome)
        .preferredColorScheme(theme.scheme)
        .tint(theme.ink)
        .fontDesign(.monospaced)
        .alert("Replace the token?", isPresented: Binding(get: { model.pendingCode != nil }, set: { if !$0 { model.keepToken() } })) {
            Button("Replace", role: .destructive) { if let why = model.replaceWithCode() { model.notice = why } }
            Button("Keep", role: .cancel) { model.keepToken() }
        } message: {
            Text("\(model.pendingCode?.hub.name ?? "This hub") already has a token. The code carries another one.")
        }
    }

    /// The cover: in the app switcher, and while the screen is recorded or mirrored. A
    /// screenshot itself cannot be refused on iOS.
    private var covered: Bool { model.settings.cover && phase != .active }
}

/// What stands in front of the panes while the app is not the active one.
struct Cover: View {
    @Environment(\.theme) private var theme
    var body: some View {
        ZStack {
            theme.bg.ignoresSafeArea()
            PixelText(text: "muxway", px: 4, color: theme.dim)
        }
        .accessibilityHidden(true)
    }
}

/// A line for the owner, over the content until it is tapped away.
struct NoticeBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        if let text = model.notice ?? model.sendError {
            Button {
                model.notice = nil
                model.sendError = nil
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    Text("!").font(Term.ui(13, bold: true))
                    Text(text).font(Term.ui(13)).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Text("[x]").font(Term.ui(13, bold: true)).accessibilityHidden(true)
                }
                .foregroundStyle(theme.alert)
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(theme.panel)
                .overlay(Rectangle().stroke(theme.alert, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8).padding(.top, 44)
            .accessibilityLabel(text)
            .accessibilityHint("Dismisses the message")
            .accessibilityIdentifier("notice")
        }
    }
}
