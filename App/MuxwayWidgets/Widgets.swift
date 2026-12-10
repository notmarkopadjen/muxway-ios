import MuxwayProtocol
import SwiftUI
import WidgetKit

/// The iPhone's glanceable surfaces: the board on the Home Screen and in StandBy (on iPhone
/// Duo, the display that faces the owner in the tent and the book pose), and the watch's three
/// views on the Lock Screen. They draw the board the app saved after its last listing. This
/// extension makes no request and holds no token; a tap opens the app, and nothing here writes.
@main
struct MuxwayPhoneWidgets: WidgetBundle {
    var body: some Widget {
        BoardWidget()
        LockSummaryWidget()
        LockRowsWidget()
    }
}

struct BoardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "muxway.board", provider: BoardProvider()) { entry in
            BoardWidgetHost(entry: entry)
        }
        .configurationDisplayName("muxway")
        .description("The panes that wait for you, first. Current while the app is open or was a moment ago.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Reads what only WidgetKit knows (the family) and what the app saved (the theme).
struct BoardWidgetHost: View {
    let entry: BoardEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let theme = Theme(tokens: BoardStore.theme, highContrast: contrast == .increased)
        BoardWidgetView(entry: entry, medium: family == .systemMedium, theme: theme)
            .widgetURL(BoardWidgetView.target(entry))
            .containerBackground(for: .widget) { theme.bg }
    }
}

struct LockSummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "muxway.summary", provider: BoardProvider()) { entry in
            SummaryView(entry: entry).widgetURL(WidgetLink.app).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("muxway")
        .description("How many panes wait for you.")
        .supportedFamilies([.accessoryCircular, .accessoryInline])
    }
}

struct LockRowsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "muxway.rows", provider: BoardProvider()) { entry in
            RowsView(entry: entry).widgetURL(BoardWidgetView.target(entry)).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("muxway panes")
        .description("The panes that wait, first.")
        .supportedFamilies([.accessoryRectangular])
    }
}
