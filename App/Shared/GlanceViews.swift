import MuxwayProtocol
import SwiftUI
import WidgetKit

/// One moment of a glanceable surface: the board, and what is wrong with it if anything.
struct BoardEntry: TimelineEntry {
    let date: Date
    let board: Board
    /// What is wrong with the board, in words; nil when it is current.
    let problem: String?
    /// The Smart Stack lifts the widget while a pane waits.
    var relevance: TimelineEntryRelevance? {
        TimelineEntryRelevance(score: problem == nil && board.waiting > 0 ? Float(50 + min(board.waiting, 10) * 5) : 0)
    }

    /// `?2` while panes wait, `⟳1` while some work, `✓` when all is quiet.
    var summary: String { Glance.summary(board, problem: problem) }
    var words: String { Glance.words(board, problem: problem) }

    /// The entries for `board` from `date` on: what it says now and, if it is current now, a
    /// second entry at the moment it goes stale, so no surface shows an old count as current.
    static func entries(_ board: Board, connected: Bool, from date: Date) -> [BoardEntry] {
        let problem = Glance.problem(board, now: Int64(date.timeIntervalSince1970), connected: connected)
        var out = [BoardEntry(date: date, board: board, problem: problem)]
        if problem == nil {
            let staleAt = Date(timeIntervalSince1970: TimeInterval(Glance.staleAt(board)))
            if staleAt > date { out.append(BoardEntry(date: staleAt, board: board, problem: Glance.stale)) }
        }
        return out
    }
}

/// The summary in the accessory families: a complication on a watch face, a Lock Screen widget
/// on the phone. Whatever holds it tints it, so the mark and the words carry the meaning.
struct SummaryView: View {
    let entry: BoardEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let total = max(entry.board.rows.count, 1)
        switch family {
        case .accessoryInline:
            Text("muxway \(entry.summary) · \(entry.words)")
        #if os(watchOS)
        case .accessoryCorner:
            Text(entry.summary)
                .font(.system(.title3, design: .monospaced).bold())
                .widgetLabel { Text(entry.words) }
        #endif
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

/// The top rows in the rectangular accessory family: the Smart Stack, and the Lock Screen.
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
                        .privacySensitive()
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
