import MuxwayProtocol
import SwiftUI

@main
struct MuxwayWatchApp: App {
    @State private var model = WatchModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            BoardList()
                .environment(model)
                .fontDesign(.monospaced)
                .onAppear { model.start() }
                .onChange(of: phase) { _, now in if now == .active { model.ask() } }
        }
    }
}

extension Color {
    init(hex: UInt32) {
        let c = BoardStore.rgb(hex)
        self.init(red: c.0, green: c.1, blue: c.2)
    }
}

/// The watch draws on black whatever the theme: the wrist is an always-on screen. The ink and
/// the attention hue are the theme's.
struct WatchInk {
    let tokens: ThemeTokens
    var ink: Color { Color(hex: tokens.dark ? tokens.ink : ThemeTokens.amber.ink) }
    var dim: Color { Color(hex: tokens.dark ? tokens.dimText : ThemeTokens.amber.dimText) }
    /// A waiting pane's hue on the watch; the glyph and the word carry the meaning, the hue follows.
    var attention: Color { Color(hex: tokens.dark ? tokens.watchAttention : ThemeTokens.amber.watchAttention) }

    func color(_ status: Lens.Status) -> Color {
        switch status {
        case .waiting: return attention
        case .working, .later: return dim
        default: return ink
        }
    }
}

/// The board: every pane ranked, what waits first.
struct BoardList: View {
    @Environment(WatchModel.self) private var model
    /// `-screen pane` or `-screen reply` with the fixture opens the first pane, for a screenshot.
    @State private var path: [String] = {
        #if DEBUG
        let d = UserDefaults.standard
        if d.string(forKey: "fixture") == "demo", let screen = d.string(forKey: "screen"), screen == "pane" || screen == "reply" {
            return ["alice-laptop/work/1.0"]
        }
        #endif
        return []
    }()

    var body: some View {
        let ink = WatchInk(tokens: model.theme)
        NavigationStack(path: $path) {
            List {
                if let problem = model.problem {
                    Text(problem).font(.system(.footnote, design: .monospaced)).foregroundStyle(ink.dim)
                        .accessibilityIdentifier("board.problem")
                }
                ForEach(model.board.rows, id: \.address) { row in
                    NavigationLink(value: row.address) {
                        HStack(spacing: 6) {
                            Text(row.glyph ?? "·").font(.system(.body, design: .monospaced).bold())
                                .foregroundStyle(ink.color(row.status)).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(row.named).font(.system(.body, design: .monospaced)).lineLimit(1)
                                    .foregroundStyle(ink.color(row.status))
                                if let word = row.word {
                                    Text(row.text.isEmpty ? word : "\(word) · \(row.text)").font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(ink.dim).lineLimit(1)
                                }
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(row.named)
                        .accessibilityValue(row.word ?? "quiet")
                    }
                }
                if model.board.rows.isEmpty && model.problem == nil {
                    Text("no panes").font(.system(.footnote, design: .monospaced)).foregroundStyle(ink.dim)
                }
            }
            .navigationTitle("muxway")
            .navigationDestination(for: String.self) { address in WatchPane(address: address) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.ask() } label: { SwiftUI.Label("Ask the phone", systemImage: "arrow.clockwise") }
                }
            }
        }
    }
}

/// One pane: its tail, scrolled with the crown, and the reply menu behind the primary action.
struct WatchPane: View {
    let address: String
    @Environment(WatchModel.self) private var model
    @State private var replying: Bool = {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "fixture") == "demo" && UserDefaults.standard.string(forKey: "screen") == "reply"
        #else
        return false
        #endif
    }()

    var body: some View {
        let ink = WatchInk(tokens: model.theme)
        let row = model.board.rows.first { $0.address == address }
        let lines = model.tail?.address == address ? model.tail?.lines ?? [] : []
        let plain = lines.map { Ansi.plain($0) }
        // Claude Code's screen reshaped for a small one: its body, and the rows it pins.
        let shaped = ClaudeLens.runs(model.tail?.command ?? "") ? ClaudeLens.shape(plain, forced: false) : nil
        let shown = shaped.map { ($0.body + $0.pinned).filter { $0 >= 0 && $0 < lines.count }.map { lines[$0] } } ?? lines
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !model.tailError.isEmpty {
                        Text(model.tailError).font(.system(.footnote, design: .monospaced)).foregroundStyle(ink.dim)
                    }
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, line in
                        Text(WatchPane.styled(line, ink: ink)).font(.system(size: 11, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
            }
            .onChange(of: shown.count) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
        }
        .navigationTitle(row?.name ?? "pane")
        .toolbar {
            ToolbarItem(placement: .bottomBar) {
                // Double tap opens the reply menu and sends nothing.
                Button("Reply") { replying = true }
                    .handGestureShortcut(.primaryAction)
                    .accessibilityIdentifier("pane.reply")
            }
        }
        .sheet(isPresented: $replying) { ReplyMenu(address: address, lines: plain) }
        .task(id: address) {
            while !Task.isCancelled {
                model.read(address)
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    /// A row of the tail with its colours, the default ink the theme's.
    static func styled(_ line: String, ink: WatchInk) -> AttributedString {
        var out = AttributedString()
        for span in Ansi.rows(line, cols: 0).first ?? [] {
            var a = AttributedString(span.text)
            var color = ink.ink
            if span.style.fg != Ansi.default {
                if span.style.fg & Ansi.rgb != 0 {
                    color = Color(hex: UInt32(truncatingIfNeeded: span.style.fg & 0xffffff))
                } else if span.style.fg < 16 {
                    let base: [UInt32] = [0x6c6c6c, 0xff6e67, 0xa8e6a0, 0xffd36b, 0x7ab8ff, 0xe0a8ff, 0x8ae8ff, 0xd0d0d0]
                    color = Color(hex: base[span.style.fg % 8])
                }
            }
            if span.style.dim { color = ink.dim }
            a.foregroundColor = color
            out.append(a)
        }
        if out.characters.isEmpty { out = AttributedString(" ") }
        return out
    }
}

/// What the wrist can say to a pane: a question's answers, Claude's own choices, the common
/// keys, a typed or dictated line, later or wake, and *phone*.
struct ReplyMenu: View {
    let address: String
    let lines: [String]
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""

    private static let keys: [(String, String)] = [
        ("Enter", "Enter"), ("Escape", "Esc"), ("C-c", "^C"), ("Tab", "Tab"), ("BTab", "S-Tab"), ("Up", "↑"), ("Down", "↓"),
    ]

    var body: some View {
        let row = model.board.rows.first { $0.address == address }
        let writable = model.tail?.address == address && model.tail?.writable == true
        let own = ClaudeLens.runs(model.tail?.command ?? "") ? ClaudeLens.choices(lines) : []
        List {
            if !model.said.isEmpty { Text(model.said).font(.system(.footnote, design: .monospaced)).accessibilityIdentifier("reply.said") }
            if writable {
                if let row, !row.choices.isEmpty {
                    Section("answer") {
                        ForEach(row.choices, id: \.self) { c in Button(c) { model.answer(address, c) } }
                    }
                }
                if !own.isEmpty {
                    Section("claude") {
                        ForEach(own, id: \.digit) { c in
                            Button("\(String(c.digit)) \(c.label)") { model.text(address, String(c.digit), enter: false) }
                        }
                    }
                }
                Section("keys") {
                    ForEach(ReplyMenu.keys, id: \.0) { k in Button(k.1) { model.key(address, k.0) }.accessibilityLabel(k.0) }
                }
                Section("type…") {
                    // The system's own input: dictation, scribble or the keyboard.
                    TextField("type…", text: $typed)
                    Button("Send") { model.text(address, typed); typed = "" }.disabled(typed.isEmpty)
                }
                Section {
                    Button(row?.later == true ? "wake" : "later") { model.later(address, on: row?.later != true) }
                }
            } else {
                Text("read only from here").font(.system(.footnote, design: .monospaced))
            }
            Section {
                Button("phone") { model.openOnPhone(address) }
                Button("close") { dismiss() }
            }
        }
        .onAppear { model.said = "" }
    }
}
