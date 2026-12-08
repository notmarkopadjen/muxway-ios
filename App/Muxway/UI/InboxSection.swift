import MuxwayClient
import MuxwayProtocol
import SwiftUI

/// *Inbox*: every pane that waits for its owner, oldest first, the parked ones last. A
/// question's answers are buttons in its row.
struct InboxSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let _ = model.tick
        let rows = model.waiting
        let awake = rows.filter { !$0.later }
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    RuleHeading(title: awake.isEmpty ? "nothing waits" : "\(awake.count) waiting")
                    ForEach(rows) { p in InboxRow(pane: p) }
                    if rows.isEmpty {
                        Text("a pane that asks, wants a permission, idles or finishes is listed here").font(Term.ui(12)).foregroundStyle(theme.dim)
                    }
                }
                .padding(10)
            }
            .refreshable { await model.listAll() }
            .background(theme.bg)
            .appBar("inbox", title: "INBOX", signature: "\(awake.count)", active: model.section == .inbox, actions: {
                [
                    BarAction(id: "oldest", title: "Open the oldest", glyph: "1", icon: .oldest, disabled: Inbox.oldest(rows) == nil) {
                        if let p = Inbox.oldest(rows) { model.openPane(p.key) }
                    },
                    BarAction(id: "refresh", title: "Refresh", glyph: "<>", icon: .refresh) { model.refreshList() },
                ]
            })
        }
    }
}

private struct InboxRow: View {
    let pane: Pane
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let a = pane.attention
        let kind = a?.kind ?? "waiting"
        let choices = pane.writable ? Input.choices(a?.choices ?? []) : []
        let parked = pane.later
        let hot = !parked
        let host = model.host(of: pane.key)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("[\(parked ? "☾" : (Lens.glyph(.waiting, kind) ?? "!"))]").font(Term.ui(13, bold: true))
                    .foregroundStyle(hot ? theme.bright : theme.dim).accessibilityHidden(true)
                Text(pane.place).font(Term.ui(12)).foregroundStyle(theme.dim).lineLimit(1).truncationMode(.head)
                Spacer(minLength: 4)
                Text(model.ago(a?.at ?? 0)).font(Term.ui(11)).foregroundStyle(theme.dim)
            }
            Text("\(kind) · \(pane.tab)".uppercased()).font(Term.ui(14, bold: true)).foregroundStyle(hot ? theme.bright : theme.dim)
                .accessibilityAddTraits(.isHeader)
            if let text = a?.text, !text.isEmpty { Text(text).font(Term.ui(13)).foregroundStyle(theme.ink) }
            HStack(spacing: 8) {
                ForEach(choices, id: \.self) { c in
                    Button("[\(c)]") { model.answer(pane.key, choice: c) }
                        .buttonStyle(BracketButtonStyle())
                        .accessibilityLabel("Answer \(c)")
                        .accessibilityIdentifier("inbox.choice.\(c)")
                }
                Button("[open]") { model.openPane(pane.key) }
                    .buttonStyle(BracketButtonStyle(filled: choices.isEmpty))
                    .accessibilityLabel("Open \(pane.tab)")
                    .accessibilityIdentifier("inbox.open.\(pane.address)")
                if pane.writable && host?.later == true {
                    Button(parked ? "[wake]" : "[later]") { parked ? model.later(pane.key, on: false) : model.later(pane.key, on: true) }
                        .buttonStyle(BracketButtonStyle())
                        .accessibilityIdentifier(parked ? "inbox.wake" : "inbox.later")
                }
            }
            .padding(.top, 2)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(Rectangle().stroke(hot ? theme.bright : theme.rule, style: StrokeStyle(lineWidth: 1, dash: parked ? [3, 3] : [])))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox.row.\(pane.address)")
    }
}
