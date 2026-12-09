import MuxwayProtocol
import SwiftUI
import WidgetKit

/// The link a tap on a row opens: `muxway://open?pane=<key>`, which the app validates as it
/// validates every link (the key's grammar, then that the pane is listed).
enum WidgetLink {
    static let app = URL(string: "muxway://open")

    static func pane(_ key: String) -> URL? {
        guard Keys.valid(key) else { return nil }
        var c = URLComponents()
        c.scheme = "muxway"
        c.host = "open"
        c.queryItems = [URLQueryItem(name: "pane", value: key)]
        return c.url
    }
}

/// The widget on the Home Screen and in StandBy, small and medium: the heading, the summary
/// (`?2`, `⟳1`, `✓`) with its words, and the top rows, in the owner's theme. It is given its
/// family and theme rather than reading them, so a test can draw it without WidgetKit.
///
/// Where the system recolours a widget (StandBy at night, a tinted Home Screen) the glyph and
/// the word carry the meaning; the widget's outer shape is the system's.
struct BoardWidgetView: View {
    let entry: BoardEntry
    let medium: Bool
    let theme: Theme

    // Whether a notice's own text is on the board at all is the app's decision (*notification
    // text*); the widget shows it only where there is room, in the medium family.
    private var waiting: Bool { entry.problem == nil && entry.board.waiting > 0 }
    private var rows: [Row] { entry.problem == nil ? entry.board.shown(medium ? 4 : 3) : [] }
    private var hidden: Int { entry.problem == nil ? entry.board.hidden(medium ? 4 : 3) : 0 }

    var body: some View {
        Group {
            if medium {
                HStack(alignment: .top, spacing: 10) {
                    head.frame(width: 92, alignment: .leading)
                    Rectangle().fill(theme.rule).frame(width: 1).accessibilityHidden(true)
                    list
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    head
                    list
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.theme, theme)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("muxway, \(entry.words)")
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 3) {
            PixelText(text: "muxway")
            Text(entry.summary)
                .font(Term.ui(medium ? 30 : 26, bold: true, relativeTo: .largeTitle))
                .foregroundStyle(waiting ? theme.bright : theme.ink)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .widgetAccentable()
                .accessibilityHidden(true)
            Text(entry.words)
                .font(Term.ui(11, relativeTo: .caption))
                .foregroundStyle(entry.problem == nil ? theme.dim : theme.ink)
                .lineLimit(2)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var list: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(rows, id: \.address) { row in
                if medium, let url = WidgetLink.pane(row.address) {
                    Link(destination: url) { line(row) }
                } else {
                    line(row)
                }
            }
            if hidden > 0 {
                Text("+\(hidden) more").font(Term.ui(10, relativeTo: .caption2)).foregroundStyle(theme.dim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ row: Row) -> some View {
        let waits = row.state == Board.waiting
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(row.glyph ?? "·").accessibilityHidden(true)
                Text(row.named).privacySensitive()
                if medium, let word = row.word {
                    Spacer(minLength: 4)
                    Text(word).foregroundStyle(waits ? theme.bright : theme.dim)
                }
            }
            .font(Term.ui(12, bold: waits, relativeTo: .footnote))
            .foregroundStyle(waits ? theme.bright : (row.state == Board.working ? theme.ink : theme.dim))
            .lineLimit(1)
            if medium, waits, !row.text.isEmpty {
                Text(row.text).font(Term.ui(10, relativeTo: .caption2)).foregroundStyle(theme.dim).lineLimit(1).privacySensitive()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.named), \(row.word ?? "quiet")")
    }
}

extension BoardWidgetView {
    /// Where a tap on the widget as a whole goes: the pane that has waited longest, else the app.
    /// A small widget has one target; a medium one has a link per row besides.
    static func target(_ entry: BoardEntry) -> URL? {
        guard entry.problem == nil, let first = entry.board.rows.first, first.state == Board.waiting else { return WidgetLink.app }
        return WidgetLink.pane(first.address) ?? WidgetLink.app
    }
}
