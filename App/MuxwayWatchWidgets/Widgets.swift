import MuxwayProtocol
import SwiftUI
import WidgetKit

/// The watch's glanceable surfaces: complications on any face, and the rectangular one in the
/// Smart Stack. They draw the last board the phone sent. A face tints or inverts whatever it
/// holds, so the glyph and the word carry the meaning, never a colour alone.
@main
struct MuxwayWidgets: WidgetBundle {
    var body: some Widget {
        SummaryWidget()
        RowsWidget()
    }
}

struct BoardEntry: TimelineEntry {
    let date: Date
    let board: Board
    /// What is wrong with the board, in words; nil when it is current.
    let problem: String?
    /// The Smart Stack lifts the widget while a pane waits.
    var relevance: TimelineEntryRelevance? {
        TimelineEntryRelevance(score: problem == nil && board.waiting > 0 ? Float(50 + min(board.waiting, 10) * 5) : 0)
    }

    static func now() -> BoardEntry {
        let board = BoardStore.load()
        let date = Date()
        return BoardEntry(date: date, board: board, problem: BoardStore.problem(board, now: Int64(date.timeIntervalSince1970)))
    }

    /// `?2` while panes wait, `⟳1` while some work, `✓` when all is quiet.
    var summary: String {
        if problem != nil { return "–" }
        if board.waiting > 0 { return "?\(board.waiting)" }
        if board.working > 0 { return "⟳\(board.working)" }
        return "✓"
    }

    var words: String {
        if let problem { return problem }
        let n = board.rows.count
        if board.waiting > 0 { return "\(board.waiting) waiting of \(n)" }
        if board.working > 0 { return "\(board.working) working of \(n)" }
        return n == 1 ? "1 pane, quiet" : "\(n) panes, quiet"
    }
}

struct BoardProvider: TimelineProvider {
    func placeholder(in context: Context) -> BoardEntry {
        BoardEntry(date: Date(), board: Board(rows: [Row(address: "alice-laptop/work/1.0", name: "build", state: Board.waiting, kind: "question", at: 0, text: "")], at: 0, live: true), problem: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (BoardEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : .now())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BoardEntry>) -> Void) {
        let entry = BoardEntry.now()
        // A second entry at the moment the board goes stale, so a face never shows an old count as current.
        var entries = [entry]
        if entry.problem == nil {
            let staleAt = Date(timeIntervalSince1970: TimeInterval(entry.board.at + Board.staleSeconds + 1))
            if staleAt > entry.date { entries.append(BoardEntry(date: staleAt, board: entry.board, problem: "stale")) }
        }
        completion(Timeline(entries: entries, policy: .after(Date(timeIntervalSinceNow: 15 * 60))))
    }
}

/// The summary: how many wait, as a count and as a part of all panes.
struct SummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "muxway.summary", provider: BoardProvider()) { entry in
            SummaryView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("muxway")
        .description("How many panes wait for you.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

struct SummaryView: View {
    let entry: BoardEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let total = max(entry.board.rows.count, 1)
        switch family {
        case .accessoryInline:
            Text("muxway \(entry.summary) · \(entry.words)")
        case .accessoryCorner:
            Text(entry.summary)
                .font(.system(.title3, design: .monospaced).bold())
                .widgetLabel { Text(entry.words) }
        default:
            Gauge(value: Double(entry.problem == nil ? entry.board.waiting : 0), in: 0...Double(total)) {
                Text("mx")
            } currentValueLabel: {
                Text(entry.summary).font(.system(.body, design: .monospaced).bold())
            }
            .gaugeStyle(.accessoryCircular)
            .accessibilityLabel("muxway")
            .accessibilityValue(entry.words)
        }
    }
}

/// The top rows: the rectangular complication, and the Smart Stack's widget.
struct RowsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "muxway.rows", provider: BoardProvider()) { entry in
            RowsView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("muxway panes")
        .description("The panes that wait, first.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct RowsView: View {
    let entry: BoardEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let problem = entry.problem {
                Text("muxway").font(.system(.headline, design: .monospaced))
                Text(problem).font(.system(.caption, design: .monospaced))
            } else if entry.board.rows.isEmpty {
                Text("muxway").font(.system(.headline, design: .monospaced))
                Text("no panes").font(.system(.caption, design: .monospaced))
            } else {
                ForEach(entry.board.shown(3), id: \.address) { row in
                    Text("\(row.glyph ?? "·") \(row.named)")
                        .font(.system(.caption, design: .monospaced).weight(row.state == Board.waiting ? .bold : .regular))
                        .lineLimit(1)
                }
                let hidden = entry.board.hidden(3)
                if hidden > 0 { Text("+\(hidden) more").font(.system(.caption2, design: .monospaced)) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("muxway, \(entry.words)")
    }
}
