import MuxwayClient
import MuxwayProtocol
import MuxwayShared
import SwiftUI

@main
struct MuxwayApp: App {
    @State private var model: AppModel
    @State private var notifier: Notifier
    @State private var watch: WatchBridge
    @State private var widgets: WidgetBridge
    @Environment(\.scenePhase) private var phase

    init() {
        let launch = Launch.read()
        let model = MuxwayApp.makeModel(launch)
        let notifier = Notifier(model: model)
        _model = State(initialValue: model)
        _notifier = State(initialValue: notifier)
        _watch = State(initialValue: WatchBridge(model: model))
        _widgets = State(initialValue: WidgetBridge(model: model))
        // Siri's actions use this model, also when iOS starts the app only to run one.
        Voice.model = model
        MuxwayApp.open(launch, model)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onOpenURL { url in
                    if let why = model.openLink(url.absoluteString) { model.notice = why }
                }
                .onChange(of: phase, initial: true) { _, now in
                    switch now {
                    case .active:
                        model.start()
                        notifier.foreground()
                    case .background:
                        notifier.background()
                    default:
                        break
                    }
                }
                .task {
                    notifier.start()
                    watch.start()
                    model.onListed = { [notifier, watch, widgets] in
                        notifier.listed()
                        watch.listed()
                        widgets.listed()
                    }
                    widgets.listed()
                }
        }
        .backgroundTask(.appRefresh(Notifier.refreshId)) { await notifier.refresh() }
    }

    private static func makeModel(_ launch: Launch) -> AppModel {
        // A debug build only: a release build holds neither the fixture hub nor a way to be
        // handed a hub from outside (the launch arguments are not read there either).
        #if DEBUG
        if let name = launch.fixture {
            // Synthetic content only: the screenshots' and the UI tests' stand-in for a hub.
            let hub = FixtureHub(name)
            let store = MemoryStore()
            let model = AppModel(tokens: MemoryTokens(), store: store, debug: true, model: Build.model, userAgent: Build.userAgent, transport: hub)
            // `-uitestToken` hands the fixture another token (it refuses any but its own);
            // `-screen hubs` starts with no hub at all, for the connect form.
            if launch.screen != "hubs" { _ = model.saveHub(id: nil, name: "home", url: FixtureHub.url, token: launch.token ?? FixtureHub.token) }
            if let theme = launch.theme { var s = model.settings; s.theme = theme; model.saveSettings(s) }
            return model
        }
        if let url = launch.hub, let token = launch.token {
            let model = AppModel(tokens: MemoryTokens(), store: MemoryStore(), debug: true, model: Build.model, userAgent: Build.userAgent)
            _ = model.saveHub(id: nil, name: "test", url: url, token: token)
            if let theme = launch.theme { var s = model.settings; s.theme = theme; model.saveSettings(s) }
            return model
        }
        #endif
        let tokens = KeychainTokens(), store = DefaultsStore()
        if launch.reset {
            for hub in Hubs.decode(store.string("hubs"), debug: true) { tokens.delete(hub: hub.id) }
            store.set("hubs", nil)
        }
        let model = AppModel(tokens: tokens, store: store, debug: Build.debug, model: Build.model, userAgent: Build.userAgent)
        if let theme = launch.theme { var s = model.settings; s.theme = theme; model.saveSettings(s) }
        return model
    }

    /// Where a screenshot run opens the app.
    private static func open(_ launch: Launch, _ model: AppModel) {
        if !model.hasToken { model.section = .settings; return }
        guard let screen = launch.screen else { return }
        switch screen {
        case "inbox": model.section = .inbox
        case "mail": model.section = .mail
        case "settings", "hubs": model.section = .settings
        case "pane", "tiles":
            Task { @MainActor in
                await model.listAll()
                let keys = model.stripPanes.map(\.key)
                guard let first = keys.first else { return }
                model.openPane(first)
                if screen == "tiles", keys.count > 1 { model.addPane(keys[1]); model.focus(first) }
            }
        default: break
        }
    }
}
