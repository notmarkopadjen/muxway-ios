import MuxwayClient
import MuxwayProtocol
import MuxwayShared
import SwiftUI
import VisionKit

/// *Settings*: the hubs, what the owner sets, the admin section for an admin token, and help.
struct SettingsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var editing: HubForm?
    @State private var scanning = false
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    hubs
                    preferences
                    watchPart
                    siriPart
                    more
                }
                .padding(10)
                .toggleStyle(RetroToggleStyle())
                .font(Term.ui(14))
                .foregroundStyle(theme.ink)
            }
            .background(theme.bg)
            .navigationDestination(for: String.self) { page in
                switch page {
                case "help": HelpPage()
                default: AdminPage(hub: String(page.dropFirst(6)))
                }
            }
            .appBar("settings", title: "SETTINGS", active: model.section == .settings && path.isEmpty, actions: {
                [
                    BarAction(id: "add", title: "Add a hub", glyph: "+", icon: .add) { editing = HubForm() },
                    BarAction(id: "scan", title: "Scan a connect code", glyph: "#", icon: .scan) { scanning = true },
                ]
            })
        }
        .sheet(item: $editing) { form in HubFormSheet(form: form).environment(\.theme, theme).fontDesign(.monospaced) }
        .sheet(isPresented: $scanning) {
            ScanSheet { text in
                scanning = false
                if let why = model.connectWithCode(text) { model.notice = why }
            }
            .environment(\.theme, theme)
        }
    }

    private var hubs: some View {
        VStack(alignment: .leading, spacing: 8) {
            RuleHeading(title: "hubs")
            if model.settings.hubs.isEmpty {
                Text("no hub yet. Add one with its address and a token, or scan the connect code your hub's owner page draws.")
                    .font(Term.ui(12)).foregroundStyle(theme.dim)
            }
            ForEach(model.settings.hubs) { hub in
                let conn = model.conn(hub.id)
                Button { editing = HubForm(hub: hub) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(hub.name).font(Term.ui(14, bold: true))
                            Spacer()
                            Text(model.hasToken(for: hub.id) ? (conn?.listError == nil ? (conn?.listed == true ? "CONNECTED" : "…") : "ERROR") : "NO TOKEN")
                                .font(Term.ui(11, bold: true))
                        }
                        Text(hub.url).font(Term.ui(11)).foregroundStyle(theme.dim).lineLimit(1).truncationMode(.middle)
                        if let e = conn?.listError { Text("! \(e)").font(Term.ui(11)).foregroundStyle(theme.alert) }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .overlay(Rectangle().stroke(theme.rule, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("hub.\(hub.name)")
            }
            HStack(spacing: 8) {
                Button("[+ hub]") { editing = HubForm() }.buttonStyle(BracketButtonStyle(filled: model.settings.hubs.isEmpty))
                    .accessibilityIdentifier("hubs.add")
                Button("[scan a code]") { scanning = true }.buttonStyle(BracketButtonStyle())
                    .accessibilityIdentifier("hubs.scan")
            }
        }
    }

    private func bind<T>(_ path: WritableKeyPath<MuxwayClient.Settings, T>) -> Binding<T> {
        Binding(get: { model.settings[keyPath: path] }, set: { v in var s = model.settings; s[keyPath: path] = v; model.saveSettings(s) })
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 6) {
            RuleHeading(title: "look")
            HStack(spacing: 8) {
                Text("theme")
                Spacer()
                ForEach(MuxwayClient.Settings.themes, id: \.self) { name in
                    Button("[\(name)]") { var s = model.settings; s.theme = name; model.saveSettings(s) }
                        .buttonStyle(BracketButtonStyle(filled: model.settings.theme == name, size: 12))
                        .accessibilityLabel("Theme \(name)")
                        .accessibilityAddTraits(model.settings.theme == name ? [.isSelected] : [])
                        .accessibilityIdentifier("theme.\(name)")
                }
            }
            .frame(minHeight: 44)
            stepper("text", bind(\.textSize), 6...24, unit: "pt")
            Toggle("effects (the tube warming up)", isOn: bind(\.effects))
            Toggle("reflow rows a tile does not size", isOn: bind(\.reflow))
            RuleHeading(title: "panes").padding(.top, 8)
            stepper("read every", bind(\.refreshSeconds), 1...60, unit: "s")
            stepper("lines kept", bind(\.lines), 10...2000, unit: "", step: 50)
            Toggle("names on the screen are links", isOn: bind(\.names))
            Toggle("suggest the next word in a shell", isOn: bind(\.suggest))
            Button("[forget the sent lines]") { model.forgetRecent() }.buttonStyle(BracketButtonStyle(size: 12))
                .disabled(model.recent.isEmpty)
            RuleHeading(title: "attention").padding(.top, 8)
            Toggle("notify when a pane waits", isOn: bind(\.notify))
            Text("muxway follows your panes while it is open, and for a moment after you leave it. iOS runs nothing of an app that is closed: a question asked then is shown when you come back.")
                .font(Term.ui(11)).foregroundStyle(theme.dim)
            Toggle("show the pane's text in a notification", isOn: bind(\.notifyText))
            Toggle("cover the app in the app switcher", isOn: bind(\.cover))
            Text("iOS cannot refuse a screenshot; the cover hides panes in the switcher only.")
                .font(Term.ui(11)).foregroundStyle(theme.dim)
        }
    }

    private var watchPart: some View {
        VStack(alignment: .leading, spacing: 6) {
            RuleHeading(title: "watch")
            Toggle("the watch may answer and type", isOn: bind(\.watchAnswer))
            Text("off: the watch only reads. It never holds a token; every request goes through this phone.")
                .font(Term.ui(11)).foregroundStyle(theme.dim)
            Toggle("ask Claude for brief answers from the watch", isOn: bind(\.watchBrief))
        }
    }

    private var siriPart: some View {
        VStack(alignment: .leading, spacing: 6) {
            RuleHeading(title: "siri and widgets")
            Toggle("Siri and Shortcuts may read the panes", isOn: bind(\.siriRead))
                .accessibilityIdentifier("siri.read")
            Text("off: Siri is told nothing. On: it is told your panes' names, what they do and a question's answers, and may process that away from this phone. A pane's own text follows the notification setting above.")
                .font(Term.ui(11)).foregroundStyle(theme.dim)
            Toggle("Siri may answer a question", isOn: bind(\.siriAnswer))
                .disabled(!model.settings.siriRead)
                .accessibilityIdentifier("siri.answer")
            Text("only one of the answers the question offers, only with the phone unlocked, and only after Siri asked you aloud.")
                .font(Term.ui(11)).foregroundStyle(theme.dim)
            Text("The widget shows the board as this app last saw it: current while muxway is open or was a moment ago, and marked stale after ten minutes.")
                .font(Term.ui(11)).foregroundStyle(theme.dim)
                .accessibilityIdentifier("widget.note")
        }
    }

    private var more: some View {
        VStack(alignment: .leading, spacing: 8) {
            RuleHeading(title: "more")
            ForEach(model.adminHubs) { c in
                Button("[admin · \(c.name)]") { path.append("admin \(c.id)") }.buttonStyle(BracketButtonStyle())
            }
            Button("[help: gestures and keys]") { path.append("help") }.buttonStyle(BracketButtonStyle())
                .accessibilityIdentifier("settings.help")
            Text("muxway \(Build.version) · \(model.clientLabel)").font(Term.ui(11)).foregroundStyle(theme.dim)
        }
    }

    private func stepper(_ label: String, _ value: Binding<Int>, _ range: ClosedRange<Int>, unit: String, step: Int = 1) -> some View {
        HStack(spacing: 8) {
            Text(label)
            Spacer()
            Button("[-]") { value.wrappedValue = max(range.lowerBound, value.wrappedValue - step) }.buttonStyle(BracketButtonStyle(size: 12))
                .accessibilityLabel("Less \(label)")
            Text("\(value.wrappedValue)\(unit)").font(Term.ui(14, bold: true)).frame(minWidth: 52)
            Button("[+]") { value.wrappedValue = min(range.upperBound, value.wrappedValue + step) }.buttonStyle(BracketButtonStyle(size: 12))
                .accessibilityLabel("More \(label)")
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .accessibilityValue("\(value.wrappedValue) \(unit)")
    }
}

/// A hub being added or changed.
struct HubForm: Identifiable {
    let id = UUID()
    var hub: Hub?
}

/// The hub form: a name, the address, the token. The token is never shown again after saving.
struct HubFormSheet: View {
    let form: HubForm
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var url = ""
    @State private var token = ""
    @State private var error: String?
    @State private var removing = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("hub.example.com", text: $url)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("hub.url")
                    TextField("name (optional)", text: $name)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("hub.name")
                    SecureField(form.hub != nil && model.hasToken(for: form.hub!.id) ? "token (kept unless you paste another)" : "token", text: $token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("hub.token")
                } footer: {
                    Text("https only. The token is kept in the Keychain, on this device only, and is never shown again.")
                }
                if let error { Text("! \(error)").foregroundStyle(theme.alert).accessibilityIdentifier("hub.error") }
                if form.hub != nil {
                    Section { Button("Remove this hub", role: .destructive) { removing = true }.accessibilityIdentifier("hub.remove") }
                }
            }
            .font(Term.ui(15))
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .navigationTitle(form.hub == nil ? "Add a hub" : "Hub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        error = model.saveHub(id: form.hub?.id, name: name, url: url, token: token)
                        token = ""
                        if error == nil { model.section = .panes; dismiss() }
                    }
                    .accessibilityIdentifier("hub.save")
                }
            }
            .confirmationDialog("Remove \(form.hub?.name ?? "the hub") and forget its token?", isPresented: $removing, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { if let h = form.hub { model.removeHub(h.id) }; dismiss() }
                Button("Cancel", role: .cancel) {}
            }
            .onAppear { name = form.hub?.name ?? ""; url = form.hub?.url ?? "" }
        }
        .presentationBackground(theme.bg)
    }
}

/// The connect code's scanner: the system's data scanner, looking for one QR code.
struct ScanSheet: View {
    let found: (String) -> Void
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    Scanner(found: found).ignoresSafeArea(edges: .bottom)
                } else {
                    VStack(spacing: 10) {
                        Text("the camera cannot scan here").font(Term.ui(14, bold: true))
                        Text("paste the token into the hub form instead, or open the connect link on this phone").font(Term.ui(12))
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(theme.dim).padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(theme.bg)
            .navigationTitle("Scan a connect code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationBackground(theme.bg)
    }

    private struct Scanner: UIViewControllerRepresentable {
        let found: (String) -> Void

        func makeCoordinator() -> Coordinator { Coordinator(found) }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let c = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced,
                                              recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
            c.delegate = context.coordinator
            try? c.startScanning()
            return c
        }

        func updateUIViewController(_ c: DataScannerViewController, context: Context) {}

        static func dismantleUIViewController(_ c: DataScannerViewController, coordinator: Coordinator) { c.stopScanning() }

        final class Coordinator: NSObject, DataScannerViewControllerDelegate {
            let found: (String) -> Void
            private var done = false
            init(_ found: @escaping (String) -> Void) { self.found = found }

            func dataScanner(_ scanner: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
                guard !done else { return }
                for item in added {
                    // Only a connect code ends the scan; any other code is looked past.
                    if case .barcode(let code) = item, let text = code.payloadStringValue, text.hasPrefix(Setup.prefix) {
                        done = true
                        scanner.stopScanning()
                        found(text)
                        return
                    }
                }
            }
        }
    }
}

/// The hub's log tail and who is connected, for an admin token.
struct AdminPage: View {
    let hub: String
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let conn = model.conn(hub)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if let e = conn?.adminError { Text("! \(e)").font(Term.ui(12)).foregroundStyle(theme.alert) }
                RuleHeading(title: "clients")
                ForEach(Array((conn?.clients ?? []).enumerated()), id: \.offset) { _, c in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(c.who) · \(c.kind)").font(Term.ui(13, bold: true)).lineLimit(1)
                            Text("\(c.client) · seen \(model.ago(c.seen))").font(Term.ui(11)).foregroundStyle(theme.dim).lineLimit(1)
                        }
                        Spacer()
                        if c.endable, let conn { Button("[end]") { model.endSession(conn, id: c.id) }.buttonStyle(BracketButtonStyle(size: 12, tint: theme.alert)) }
                    }
                    .frame(minHeight: 44)
                }
                RuleHeading(title: "log").padding(.top, 8)
                ForEach(Array((conn?.log ?? []).reversed().enumerated()), id: \.offset) { _, l in
                    Text("\(l.level) \(l.msg) \(l.attrs.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))")
                        .font(Term.ui(11)).foregroundStyle(l.warning ? theme.alert : theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(10)
        }
        .refreshable { if let conn { model.refreshAdmin(conn) } }
        .background(theme.bg)
        .onAppear { if let conn { model.refreshAdmin(conn) } }
        .appBar("admin", title: "ADMIN", active: model.section == .settings, back: { dismiss() }, actions: {
            [BarAction(id: "refresh", title: "Refresh", glyph: "<>", icon: .refresh) { if let conn { model.refreshAdmin(conn) } }]
        })
    }
}

/// Every gesture and key, in one place.
struct HelpPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    private static let rows: [(String, String)] = [
        ("tap a row", "opens the pane"),
        ("[] in the list's bar", "pick several, then open them side by side"),
        ("hold a row, a tab or a header", "the pane's menu: beside, later, mail, rename, share"),
        ("swipe a row left", "later (park the pane); on a parked one, wake"),
        ("tap a tab", "that pane takes the focused tile's place"),
        ("swipe across the tiles", "the next or the previous pane"),
        ("swipe from the left edge, or <", "back to the list"),
        ("tap a tile", "focus; a click where the program has the mouse"),
        ("double tap a header", "zoom the tile, and back"),
        ("pinch a tile", "the text's size in that tile"),
        ("drag between tiles", "their shares of the screen"),
        ("z", "later: park the focused pane"),
        ("<>", "the next pane"),
        ("K", "show or hide the key and command rows"),
        ("+", "the add menu: a new pane, a new session, the parked and the other panes"),
        ("..", "the rest: arrangement, equal shares, zoom, mail, rename, share, close"),
        ("return", "sends the line; the line's menu types without Enter"),
        ("Ctrl+] and Ctrl+[", "the next and the previous pane, on a hardware keyboard"),
        ("?", "the inbox: what waits, with a question's answers"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                RuleHeading(title: "gestures and keys")
                ForEach(HelpPage.rows, id: \.0) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.0).font(Term.ui(13, bold: true)).foregroundStyle(theme.ink)
                        Text(row.1).font(Term.ui(12)).foregroundStyle(theme.dim)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(theme.bg)
        .appBar("help", title: "HELP", active: model.section == .settings, back: { dismiss() })
    }
}
