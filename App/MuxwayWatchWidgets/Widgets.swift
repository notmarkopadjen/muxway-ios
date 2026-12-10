import MuxwayProtocol
import SwiftUI
import WidgetKit

/// The watch's glanceable surfaces: complications on any face, and the rectangular one in the
/// Smart Stack. They draw the last board the phone sent, with the
/// views the iPhone's Lock Screen widgets share (`App/Shared`). A face tints or inverts whatever it
/// holds, so the glyph and the word carry the meaning, never a colour alone.
@main
struct MuxwayWidgets: WidgetBundle {
    var body: some Widget {
        SummaryWidget()
        RowsWidget()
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
