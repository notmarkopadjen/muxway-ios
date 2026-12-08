import MuxwayClient
import MuxwayProtocol
import SwiftUI

/// *Mail*: the talk feed of every hub, what panes wrote and mailed to one another, newest first.
struct MessagesSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let entries = model.talk
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    RuleHeading(title: entries.isEmpty ? "no messages" : "\(entries.count) messages")
                    ForEach(Array(entries.enumerated()), id: \.offset) { _, e in row(e) }
                    if entries.isEmpty {
                        Text("what one pane writes or mails to another is listed here").font(Term.ui(12)).foregroundStyle(theme.dim)
                    }
                }
                .padding(10)
            }
            .refreshable { await model.fetchTalk() }
            .background(theme.bg)
            .appBar("mail", title: "MAIL", signature: "\(model.unseen)", active: model.section == .mail, actions: {
                [BarAction(id: "seen", title: "Mark all seen", glyph: "ok", icon: .select, disabled: model.unseen == 0) { model.markTalkSeen() }]
            })
            .task(id: model.section == .mail && phase == .active) {
                // While the section is in front the feed is asked for every five seconds, and what
                // it shows counts as looked at.
                guard model.section == .mail, phase == .active else { return }
                while !Task.isCancelled {
                    await model.fetchTalk()
                    model.markTalkSeen()
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
            }
        }
    }

    private func row(_ e: TalkEntry) -> some View {
        let from = e.from.map { Feed.nameOf(model.panes, hub: e.hub, address: $0.address, paneId: $0.paneId) } ?? e.actor
        let to = Feed.nameOf(model.panes, hub: e.hub, address: e.to.address, paneId: e.to.paneId)
        let keys = Feed.panesOf(e).map { Keys.make(e.hub, $0) }.filter { k in model.panes.contains { $0.key == k } }
        return Button {
            if let first = keys.first { model.openPane(first); for k in keys.dropFirst() { model.addPane(k) } }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(from).font(Term.ui(13, bold: true)).lineLimit(1)
                    Text("→").accessibilityLabel("to")
                    Text(to).font(Term.ui(13, bold: true)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(model.ago(e.at)).font(Term.ui(11)).foregroundStyle(theme.dim)
                }
                .foregroundStyle(theme.talk)
                Text(Feed.shown(e)).font(Term.ui(13)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .overlay(Rectangle().stroke(theme.rule, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(keys.isEmpty)
        .accessibilityElement(children: .combine)
        .accessibilityHint(keys.isEmpty ? "" : "Opens the panes side by side")
    }
}

/// A pane's mail: what was sent to its process and what it answered, and a line to write to it.
struct MailSheet: View {
    let key: String
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        @Bindable var model = model
        let pane = model.pane(key)
        let rows = model.mailRows(key)
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if let e = model.mailboxErrors[key] { Text("! \(e)").font(Term.ui(12)).foregroundStyle(theme.alert) }
                        if rows.isEmpty { Text("no mail yet").font(Term.ui(12)).foregroundStyle(theme.dim) }
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(r.out ? "→ \(r.who.map { Feed.nameOf(model.panes, hub: Keys.hub(key), address: $0.address, paneId: $0.paneId) } ?? r.actor)"
                                               : "← \(r.who.map { Feed.nameOf(model.panes, hub: Keys.hub(key), address: $0.address, paneId: $0.paneId) } ?? r.actor)")
                                        .font(Term.ui(12, bold: true)).foregroundStyle(theme.talk).lineLimit(1)
                                    Spacer()
                                    Text(model.ago(r.at)).font(Term.ui(11)).foregroundStyle(theme.dim)
                                }
                                Text(r.text + (r.cut ? "…" : "")).font(Term.ui(13)).foregroundStyle(theme.ink)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .overlay(Rectangle().stroke(theme.rule, lineWidth: 1))
                        }
                    }
                    .padding(10)
                }
                if pane?.writable == true {
                    if let e = model.mailError { Text("! \(e)").font(Term.ui(12)).foregroundStyle(theme.alert).padding(.horizontal, 10) }
                    HStack(alignment: .bottom, spacing: 6) {
                        TextField("mail to \(pane?.tab ?? "the pane")", text: $text, axis: .vertical)
                            .lineLimit(1...6)
                            .font(Term.ui(14)).foregroundStyle(theme.ink)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(8).overlay(Rectangle().stroke(theme.rule, lineWidth: 1))
                            .accessibilityIdentifier("mail.text")
                        Button("[mail]") { model.mail(key, text: text) { text = "" } }
                            .buttonStyle(BracketButtonStyle(filled: true))
                            .disabled(model.mailing || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("mail.send")
                    }
                    .padding(10)
                }
            }
            .background(theme.bg)
            .navigationTitle("Mail · \(pane?.tab ?? "")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .task {
                while !Task.isCancelled {
                    await model.fetchMailbox(key)
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
            }
        }
        .presentationBackground(theme.bg)
    }
}
