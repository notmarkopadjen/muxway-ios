import MuxwayProtocol
import SwiftUI
import WidgetKit

/// The timeline of every glanceable surface: the saved board, read when the system asks.
struct BoardProvider: TimelineProvider {
    func placeholder(in context: Context) -> BoardEntry {
        // Synthetic: what the gallery shows before the widget has anything of its owner's.
        BoardEntry(date: Date(), board: Board(rows: [Row(address: "alice-laptop/work/1.0", name: "build", state: Board.waiting, kind: "question", at: 0, text: "")], at: 0, live: true), problem: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (BoardEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : BoardEntry.entries(BoardStore.load(), connected: BoardStore.connected, from: Date())[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BoardEntry>) -> Void) {
        let entries = BoardEntry.entries(BoardStore.load(), connected: BoardStore.connected, from: Date())
        completion(Timeline(entries: entries, policy: .after(Date(timeIntervalSinceNow: 15 * 60))))
    }
}
