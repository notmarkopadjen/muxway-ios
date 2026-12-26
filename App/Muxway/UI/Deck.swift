import MuxwayClient
import MuxwayProtocol
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The deck under the tiles, for the focused pane: the parked panes, the keys a phone keyboard
/// lacks, the program's commands, and the input line. It rides above the keyboard.
struct Deck: View {
    let showKeys: Bool
    @Binding var typing: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var phase
    @State private var typeOnly = false
    @State private var picking = false
    @State private var photoPicking = false
    @State private var photo: PhotosPickerItem?
    @StateObject private var recorder = Recorder()
    /// When the microphone cell was pressed, and whether that press is to end the clip.
    @State private var micDownAt: Date?
    @State private var micEnds = false

    var body: some View {
        @Bindable var model = model
        let key = model.view.focused
        let pane = model.pane(key)
        let writable = pane?.writable == true
        VStack(spacing: 0) {
            Rectangle().fill(theme.rule).frame(height: 1)
            ParkedChips()
            if writable {
                if let going = model.fileGoing {
                    Text(going).font(Term.ui(11)).foregroundStyle(theme.dim).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
                        .accessibilityIdentifier("file.going")
                }
                if showKeys, let pane, let row = MuxwayProtocol.Commands.forPane(pane, recent: model.recent) { CommandRow(key: key, commands: row.commands) }
                if recorder.recording {
                    clipRow(key)
                } else {
                HStack(alignment: .bottom, spacing: 6) {
                    LineBox(text: $model.line, editing: $typing) { send(key) }
                        .overlay(alignment: .leading) {
                            // The clip is with the transcriber: said in the line's place.
                            if model.hearing {
                                Text("⟳ hearing…").font(Term.ui(14)).foregroundStyle(theme.dim)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                                    .padding(.leading, 26).background(theme.bg).padding(2)
                                    .accessibilityLabel("Hearing the clip")
                                    .accessibilityIdentifier("clip.hearing")
                            }
                        }
                    Menu {
                        Toggle("Type without Enter", isOn: $typeOnly)
                        Button("Paste") { paste(key) }
                        // A file for the pane's program: into the host's inbox, its path onto the line.
                        Button("Send a file") { picking = true }
                        // The same from the photo library: the system's picker, out of process,
                        // hands over the one item picked, so the app asks for no access to the library.
                        Button("Send a photo or video") { if Stubs.photo { sendStubPhoto(key) } else { photoPicking = true } }
                        Button("Clear the line") { model.line = "" }
                    } label: {
                        Text("..").font(Term.ui(13, bold: true)).foregroundStyle(theme.ink)
                            .frame(width: 30, height: 30).overlay(Rectangle().stroke(theme.rule, lineWidth: 1))
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .frame(width: 34)
                    .accessibilityLabel("Line options")
                    .accessibilityIdentifier("line.options")
                    // The microphone: only on a hub that has a transcriber.
                    if model.hears(key) { micCell(key) }
                    Button(typeOnly ? "[type]" : "[send]") { send(key) }
                        .buttonStyle(BracketButtonStyle(filled: true, size: 12))
                        .padding(.bottom, 7)
                        .accessibilityLabel(typeOnly ? "Type" : "Send")
                        .accessibilityIdentifier("send")
                }
                .padding(.horizontal, 8).padding(.vertical, 3)
                }
                if showKeys { KeyRow(key: key) }
            } else if pane != nil {
                Text("read only: nothing can be typed here").font(Term.ui(12)).foregroundStyle(theme.dim)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .accessibilityIdentifier("readonly")
            }
            if let updated = pane.map({ _ in model.state(key).updated }), !updated.isEmpty {
                Text(updated).font(Term.ui(9)).foregroundStyle(theme.dim)
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 8)
                    .accessibilityHidden(true)
            }
        }
        .background(theme.bg)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.item]) { result in
            guard case .success(let url) = result else { return }
            Task { await upload(key, url) }
        }
        .photosPicker(isPresented: $photoPicking, selection: $photo, matching: .any(of: [.images, .videos]), preferredItemEncoding: .compatible)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task { await upload(key, item) }
        }
        // A clip belongs to the pane it was started for, and to the app in front: it is dropped
        // when the focus moves, the deck goes or the app leaves the screen.
        .onChange(of: key) { _, _ in recorder.drop() }
        .onChange(of: writable) { _, now in if !now { recorder.drop() } }
        .onChange(of: phase) { _, now in if now != .active { recorder.drop() } }
        .onDisappear { recorder.drop() }
    }

    // MARK: the microphone

    /// `◉`: held, it records until the finger lifts; tapped, until the next tap, `■`, the meter
    /// or sixty seconds. One press down starts either; how long it lasted says which it was.
    private func micCell(_ key: String) -> some View {
        Text("◉").font(Term.ui(15, bold: true)).foregroundStyle(model.hearing ? theme.dim : theme.ink)
            .frame(width: 30, height: 30).overlay(Rectangle().stroke(theme.rule, lineWidth: 1))
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            .frame(width: 34)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if micDownAt == nil { micDownAt = Date(); startClip(key) } }
                .onEnded { _ in
                    let held = micDownAt.map { Date().timeIntervalSince($0) >= Deck.holdSeconds } ?? false
                    micDownAt = nil
                    if held { finishClip(key) }
                })
            .accessibilityElement()
            .accessibilityLabel("Record a clip")
            .accessibilityHint("Its words are put on the input line")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { startClip(key) }
            .accessibilityIdentifier("clip.record")
    }

    /// A press shorter than this is a tap: the clip goes on until it is stopped.
    private static let holdSeconds = 0.5

    /// The line's place while a clip records: the meter and the seconds (a tap stops), `■`, and
    /// `✕` to drop the clip.
    private func clipRow(_ key: String) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Button { finishClip(key) } label: {
                Text("\(recorder.status) · tap to stop").font(Term.ui(14)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading).padding(.horizontal, 8)
                    .overlay(Rectangle().strokeBorder(theme.ink, lineWidth: 2))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Recording")
            .accessibilityValue(recorder.status)
            .accessibilityHint("Stops the clip and hears it")
            .accessibilityIdentifier("clip.meter")
            Button("■") { finishClip(key) }
                .buttonStyle(BracketButtonStyle(filled: true, size: 12))
                .accessibilityLabel("Stop the clip")
                .accessibilityIdentifier("clip.stop")
            Button("✕") { recorder.drop() }
                .buttonStyle(BracketButtonStyle(size: 12, tint: theme.alert))
                .accessibilityLabel("Drop the clip")
                .accessibilityIdentifier("clip.drop")
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
    }

    private func startClip(_ key: String) {
        guard !recorder.recording, !model.hearing, model.hears(key) else { return }
        typing = false
        recorder.onFull = { finishClip(key) }
        Task {
            if let why = await recorder.start() { model.sendError = why }
        }
    }

    /// The microphone closes at once; the clip goes to the hub and its words come onto the line.
    private func finishClip(_ key: String) {
        guard recorder.recording else { return }
        let wav = recorder.stop()
        Task { await model.hear(key, wav: wav) }
    }

    // MARK: files

    /// Text onto the line; an image, with no text beside it, to the pane's inbox as a PNG.
    private func paste(_ key: String) {
        let board = UIPasteboard.general
        if let s = board.string {
            model.line += Input.typed(s)
        } else if let image = board.image, let png = image.pngData() {
            Task { await model.sendFile(key, data: png, name: "pasted.png", mime: "image/png") }
        }
    }

    /// A file the owner picked: read with the access the picker granted, never kept.
    private func upload(_ key: String, _ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard Files.fits(Int64(size)) else {
            model.sendError = "A file goes up to \(Files.size(Int64(Files.maxBytes)))"
            return
        }
        guard let data = try? Data(contentsOf: url) else {
            model.sendError = "The file could not be read"
            return
        }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
        await model.sendFile(key, data: data, name: url.lastPathComponent, mime: mime)
    }

    /// A photo or a video the owner picked in the system's picker. Its size is read before its
    /// bytes are, and the model checks it again; only the type's extension travels as a name.
    private func upload(_ key: String, _ item: PhotosPickerItem) async {
        guard let picked = try? await item.loadTransferable(type: PickedMedia.self) else {
            model.sendError = "The photo could not be read"
            return
        }
        await upload(key, picked)
    }

    private func upload(_ key: String, _ picked: PickedMedia) async {
        guard let data = picked.data else {
            model.sendError = picked.bytes > 0 ? Files.tooLarge(picked.bytes) : "The photo could not be read"
            return
        }
        let name = "photo.\(picked.ext)"
        await model.sendFile(key, data: data, name: name, mime: UTType(filenameExtension: picked.ext)?.preferredMIMEType)
    }

    /// For the UI tests (`-uitestPhoto YES`): a made-up picture in place of the system's picker.
    private func sendStubPhoto(_ key: String) {
        let png = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { c in
            UIColor.green.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        Task { await upload(key, PickedMedia(data: png, bytes: Int64(png.count), ext: "png")) }
    }

    private func send(_ key: String) {
        if model.type(key, text: model.line, enter: !typeOnly) { model.line = "" }
    }
}

/// What the photo picker hands over: the item as a file of the system's, for the length of the
/// call. Its size is read first and its bytes only when they fit; nothing is copied or kept.
struct PickedMedia: Transferable {
    var data: Data?
    var bytes: Int64
    var ext: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { PickedMedia($0.file) }
        FileRepresentation(importedContentType: .movie) { PickedMedia($0.file) }
    }

    init(data: Data?, bytes: Int64, ext: String) { self.data = data; self.bytes = bytes; self.ext = ext }

    init(_ file: URL) {
        let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        bytes = size
        ext = file.pathExtension.lowercased()
        data = size > 0 && Files.fits(size) ? try? Data(contentsOf: file) : nil
    }
}

/// The panes parked for later, as chips: a tap wakes one and brings it back as a tile.
struct ParkedChips: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        let parked = model.parked
        if !parked.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("later:").font(Term.ui(11)).foregroundStyle(theme.dim).accessibilityHidden(true)
                    ForEach(parked) { p in
                        Button { model.wake(p.key) } label: {
                            Text("☾ \(p.tab)").font(Term.ui(11)).foregroundStyle(theme.dim)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .overlay(Rectangle().stroke(theme.rule, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .frame(height: 28)
                        .accessibilityLabel("Wake \(p.tab)")
                        .accessibilityIdentifier("chip.\(p.address)")
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 3)
            }
            .clipped()
        }
    }
}

/// The keys a phone keyboard lacks, tinted by group, `Esc` and `Enter` pinned at the ends.
struct KeyRow: View {
    let key: String
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let grammar = (model.host(of: key)?.keys ?? 0) >= 2
        let middle = Input.keys.filter { $0.name != "Escape" && $0.name != "Enter" && (grammar || Input.oldKeys.contains($0.name)) }
        HStack(spacing: 5) {
            keyButton("Escape", "esc")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(middle, id: \.name) { k in keyButton(k.name, k.label) }
                }
            }
            .clipped()
            keyButton("Enter", "⏎")
        }
        .padding(.horizontal, 8).padding(.bottom, 6).padding(.top, 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Keys")
    }

    /// Every key at least as wide as `^C` was and taller than it was: the arrows were half its
    /// width and hard to press (the owner's iPhone Duo, 2026-12-08).
    private func keyButton(_ name: String, _ label: String) -> some View {
        Button(label) { model.key(key, name: name) }
            .buttonStyle(BracketButtonStyle(size: 13, tint: theme.tint(Input.group(name)), minWidth: 30, minHeight: 38))
            .accessibilityLabel(KeyRow.spoken[name] ?? name)
            .accessibilityIdentifier("key.\(name)")
    }

    private static let spoken: [String: String] = [
        "Escape": "Escape", "BTab": "Shift Tab", "C-c": "Control C", "C-d": "Control D", "C-z": "Control Z", "C-l": "Control L",
        "BSpace": "Backspace", "PageUp": "Page up", "PageDown": "Page down",
    ]
}

/// The focused program's commands, and the last lines sent to a shell.
struct CommandRow: View {
    let key: String
    let commands: [MuxwayProtocol.Commands.Command]
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(Array(commands.enumerated()), id: \.offset) { _, c in
                    Button(c.label) {
                        if c.send { model.type(key, text: c.text, enter: true) } else { model.line = c.text }
                    }
                    .buttonStyle(BracketButtonStyle(size: 11, tint: tint(c.tone)))
                    .accessibilityLabel(c.send ? "Send \(c.label)" : "Fill in \(c.label)")
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 3)
        }
        .clipped()
    }

    private func tint(_ tone: MuxwayProtocol.Commands.Tone) -> Color {
        switch tone {
        case .danger: return theme.alert
        case .start: return theme.tokens.dark ? Color(hex: 0xa8e6a0) : Color(hex: 0x0b5d1e)
        case .info: return theme.tint(.nav)
        case .act: return theme.ink
        }
    }
}

/// The input line as a field that reads as one: a box in the theme's ink (doubled while it has
/// the keyboard), the prompt inside it, and while it is empty and idle a block cursor and a dim
/// `type here`. The whole box is the field's to press, never under 44 pt.
struct LineBox: View {
    @Binding var text: String
    @Binding var editing: Bool
    let onSend: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            Text(">").font(Term.ui(14, bold: true)).foregroundStyle(theme.ink).padding(.bottom, 12).accessibilityHidden(true)
            LineField(text: $text, editing: $editing, size: 14, ink: UIColor(theme.ink), dark: theme.tokens.dark, onSend: onSend)
                .frame(minHeight: 44)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty && !editing {
                        HStack(spacing: 0) {
                            Text("█").foregroundStyle(theme.ink)
                            Text(" type here").foregroundStyle(theme.dim)
                        }
                        .font(Term.ui(14))
                        .padding(.top, 12)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .accessibilityIdentifier("line")
        }
        .padding(.leading, 8).padding(.trailing, 4)
        .frame(minHeight: 46)
        .background(theme.bg)
        .overlay(Rectangle().strokeBorder(theme.ink, lineWidth: editing ? 2 : 1))
        .contentShape(Rectangle())
        // A press on the prompt or the box's margin takes the keyboard as the text itself does.
        .onTapGesture { editing = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("line.box")
    }
}

/// The input line: a text view that grows to six rows, with correction, capitalisation, smart
/// quotes and smart dashes off, since a corrected `--` is a wrong command. Return sends.
struct LineField: UIViewRepresentable {
    @Binding var text: String
    @Binding var editing: Bool
    let size: CGFloat
    let ink: UIColor
    let dark: Bool
    let onSend: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    /// The caret drawn three points wide, so it is seen against the terminal's black.
    final class Field: UITextView {
        override func caretRect(for position: UITextPosition) -> CGRect {
            var r = super.caretRect(for: position)
            r.size.width = max(r.size.width, 3)
            return r
        }
    }

    func makeUIView(context: Context) -> UITextView {
        let v = Field()
        v.delegate = context.coordinator
        v.backgroundColor = .clear
        v.autocorrectionType = .no
        v.autocapitalizationType = .none
        v.spellCheckingType = .no
        v.smartQuotesType = .no
        v.smartDashesType = .no
        v.smartInsertDeleteType = .no
        v.inlinePredictionType = .no
        v.keyboardType = .asciiCapable
        v.returnKeyType = .send
        v.textContainerInset = UIEdgeInsets(top: 12, left: 0, bottom: 10, right: 0)
        v.textContainer.lineFragmentPadding = 0
        v.isScrollEnabled = true
        v.adjustsFontForContentSizeCategory = true
        v.accessibilityLabel = "Input line"
        v.accessibilityHint = "Type here; Return sends"
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        context.coordinator.parent = self
        if v.text != text { v.text = text }
        let base = UIFont(name: Term.uiFace, size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        v.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: base, maximumPointSize: size * 2)
        v.textColor = ink
        v.tintColor = ink
        v.keyboardAppearance = dark ? .dark : .light
        // Asked for from outside the text (a press on the box around it): only when `editing`
        // turns on, as the updates see it. Asked again on every update while it was still on,
        // the line took the keyboard back from a tap on the pane that had just put it away
        // (the folded Duo, 2026-12-09: refocus, end, begin). And `wasEditing` is the updates'
        // own memory, never the delegate's: an update can still carry `editing` on just after
        // the end of editing turned it off, and read against a memory the end had reset, that
        // stale value looked like a press on the box (logged: end, turned on, begin).
        let turnedOn = editing && !context.coordinator.wasEditing
        context.coordinator.wasEditing = editing
        if turnedOn && !v.isFirstResponder { DispatchQueue.main.async { v.becomeFirstResponder() } }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView v: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 200
        let line = v.font?.lineHeight ?? 17
        let fit = v.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        // One row at least (and 44 pt to press), six at most; past that it scrolls.
        return CGSize(width: width, height: min(max(fit, 44), line * 6 + 22))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: LineField
        /// `editing` as the last update saw it, so focus is asked for only when it turns on.
        /// Written by `updateUIView` alone.
        var wasEditing = false
        init(_ parent: LineField) { self.parent = parent }

        func textViewDidChange(_ v: UITextView) {
            parent.text = v.text
            v.invalidateIntrinsicContentSize()
        }

        func textView(_ v: UITextView, shouldChangeTextIn range: NSRange, replacementText s: String) -> Bool {
            // Return sends; a newline arrives only inside a paste, and stays in the text.
            if s == "\n" { parent.onSend(); return false }
            return true
        }

        func textViewDidBeginEditing(_ v: UITextView) { parent.editing = true }
        func textViewDidEndEditing(_ v: UITextView) { parent.editing = false }
    }
}
