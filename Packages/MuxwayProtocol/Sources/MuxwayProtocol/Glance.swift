import Foundation

/// What a glanceable surface says of a board in one mark and a few words: the watch's
/// complications, the Smart Stack, and the iPhone's widget on the Home Screen, the Lock Screen
/// and in StandBy. One place, so every surface says the same.
public enum Glance {
    public static let noHub = "connect a hub"
    public static let noBoard = "no board yet"
    public static let paused = "paused"
    public static let stale = "stale"

    /// What is wrong with the board, in the words every surface uses; nil when it is current.
    /// `connected` is false when the phone holds no hub at all.
    public static func problem(_ board: Board, now: Int64, connected: Bool = true) -> String? {
        if !connected { return noHub }
        if board.at == 0 { return noBoard }
        if !board.live { return paused }
        if board.stale(now) { return stale }
        return nil
    }

    /// `?2` while panes wait, `⟳1` while some work, `✓` when all is quiet, `–` with a problem.
    public static func summary(_ board: Board, problem: String?) -> String {
        if problem != nil { return "–" }
        if board.waiting > 0 { return "?\(board.waiting)" }
        if board.working > 0 { return "⟳\(board.working)" }
        return "✓"
    }

    /// The same in words: the problem, or how many wait or work of how many.
    public static func words(_ board: Board, problem: String?) -> String {
        if let problem { return problem }
        let n = board.rows.count
        if n == 0 { return "no panes" }
        if board.waiting > 0 { return "\(board.waiting) waiting of \(n)" }
        if board.working > 0 { return "\(board.working) working of \(n)" }
        return n == 1 ? "1 pane, quiet" : "\(n) panes, quiet"
    }

    /// When a board that is current now stops being so: the moment a timeline needs a second entry.
    public static func staleAt(_ board: Board) -> Int64 {
        let (at, over) = board.at.addingReportingOverflow(Board.staleSeconds + 1)
        return over ? Int64.max : at
    }
}
