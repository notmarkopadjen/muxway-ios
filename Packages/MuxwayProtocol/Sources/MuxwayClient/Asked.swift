import Foundation
import MuxwayProtocol

/// What the owner asks by voice (Siri, a shortcut) and what is said back. Pure: which rows a
/// spoken name means, which listed choice a spoken word means, and the sentences for the board
/// and for one pane. Everything said passes `Speech.plain` first, so a pane's name or a
/// notice's text is words by the time an engine reads it and is never anything but words.
public enum Asked {
    public static let off = "Siri is off in muxway's settings."
    public static let answerOff = "Answering by voice is off in muxway's settings."
    public static let tooFast = "That was too many answers at once. Try again in a moment."
    public static let noHub = "muxway has no hub yet. Open the app to connect one."
    public static let noBoard = "muxway has no board yet. Open the app."
    public static let noPane = "muxway lists no pane of that name."

    /// The most rows a spoken name is resolved to; more than that is no answer worth asking about.
    public static let maxFits = 8

    /// A name as it is compared: its letters and digits in lower case, one space between words.
    static func fold(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        var gap = false
        for c in Speech.plain(s, max: 200).lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(c) {
                if gap && !out.isEmpty { out.append(" ") }
                gap = false
                out.append(c)
            } else {
                gap = true
            }
        }
        return String(out)
    }

    /// The words for the numbers Siri writes either way: "two" and "2" are one name.
    private static let numbers = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
        "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty",
    ]

    /// A name's words as they are heard: folded, letters apart from digits ("api2" is "api",
    /// "2"), and a number's word as its digits. Names only: a choice is never read this way.
    private static func words(_ s: String) -> [String] {
        var out: [String] = []
        for word in fold(s).split(separator: " ") {
            var run = String.UnicodeScalarView()
            var digits = false
            for c in word.unicodeScalars {
                let d = c.value >= 0x30 && c.value <= 0x39
                if !run.isEmpty && d != digits {
                    out.append(String(run))
                    run = String.UnicodeScalarView()
                }
                run.append(c)
                digits = d
            }
            if !run.isEmpty { out.append(String(run)) }
        }
        return out.map { w in numbers.firstIndex(of: w).map(String.init) ?? w }
    }

    /// A name as it is heard: "web-api2", "Web API 2" and "web api two" all read "web api 2".
    static func heard(_ s: String) -> String { words(s).joined(separator: " ") }

    /// The other ways a pane's name is said, for the system to listen for beside the name: as it
    /// reads ("web api 2") and with its numbers as words ("web api two"). Never the name itself,
    /// never anything a name's own letters and digits do not give, and no longer than a name.
    public static func spoken(_ name: String) -> [String] {
        let plain = Speech.plain(name, max: Speech.maxName)
        let read = words(plain)
        let digits = read.joined(separator: " ")
        let worded = read.map { w in Int(w).flatMap { $0 < numbers.count && String($0) == w ? numbers[$0] : nil } ?? w }.joined(separator: " ")
        var out: [String] = []
        for s in [digits, worded] where !s.isEmpty && s != plain.lowercased() && s.count <= Speech.maxName * 2 && !out.contains(s) {
            out.append(s)
        }
        return out
    }

    /// The rows `said` means: the one whose name it is exactly; else those whose names are heard
    /// the same; else those whose names begin with these words. None for nothing said.
    public static func rows(_ said: String, in board: Board) -> [Row] {
        let exact = board.rows.filter { $0.name == said }
        if exact.count == 1 { return exact }
        let want = heard(said)
        if want.isEmpty { return [] }
        let folded = board.rows.map { (row: $0, name: heard($0.name)) }.filter { !$0.name.isEmpty }
        let same = folded.filter { $0.name == want }
        if !same.isEmpty { return Array(same.map(\.row).prefix(maxFits)) }
        return Array(folded.filter { $0.name.hasPrefix(want + " ") }.map(\.row).prefix(maxFits))
    }

    /// The listed choice `said` means: itself, or the only one that reads the same. Never
    /// anything the listing does not carry.
    public static func choice(_ said: String, of choices: [String]) -> String? {
        let listed = Input.choices(choices)
        if listed.contains(said) { return said }
        let want = fold(said)
        if want.isEmpty { return nil }
        let same = listed.filter { fold($0) == want }
        return same.count == 1 ? same[0] : nil
    }

    /// How old, as it is said: "moments ago", "a minute ago", "4 minutes ago", "2 hours ago".
    public static func age(_ seconds: Int64) -> String {
        let s = max(seconds, 0)
        if s < 60 { return "moments ago" }
        if s < 120 { return "a minute ago" }
        if s < 3600 { return "\(s / 60) minutes ago" }
        if s < 7200 { return "an hour ago" }
        if s < 172_800 { return "\(s / 3600) hours ago" }
        return "\(s / 86400) days ago"
    }

    private static func since(_ board: Board, _ now: Int64) -> Int64 {
        let (age, over) = now.subtractingReportingOverflow(board.at)
        return over ? Int64.max : age
    }

    /// Why nothing of the board is said, when nothing is: no hub, no board, or a board too old
    /// to pass for news. A board listed a moment ago (`fresh`) is never stale.
    static func problem(_ board: Board, now: Int64, fresh: Bool, connected: Bool) -> String? {
        if !connected { return noHub }
        if board.at == 0 { return noBoard }
        if !fresh && board.stale(now) {
            return "The board is stale: it is from \(age(since(board, now))). Open muxway to renew it."
        }
        return nil
    }

    private static func asOf(_ board: Board, _ now: Int64, _ fresh: Bool) -> String {
        fresh ? "" : " That is as of \(age(since(board, now)))."
    }

    private static func name(_ row: Row) -> String {
        let plain = Speech.plain(row.name, max: Speech.maxName)
        return plain.isEmpty ? "A pane" : plain
    }

    /// "What's waiting": the panes that wait, the longest first, four at most by name.
    /// `fresh`: the board was listed just now; otherwise its age is said with it.
    public static func waiting(_ board: Board, now: Int64, fresh: Bool, connected: Bool = true, withText: Bool) -> String {
        if let problem = problem(board, now: now, fresh: fresh, connected: connected) { return problem }
        let rows = board.rows.filter { $0.state == Board.waiting }
        let n = board.rows.count
        var said: String
        if rows.isEmpty {
            if n == 0 {
                said = "No panes are listed."
            } else if board.working > 0 {
                said = "Nothing waits. " + (board.working == 1 ? "One pane works." : "\(board.working) panes work.")
            } else {
                said = n == 1 ? "Nothing waits. The one pane is quiet." : "Nothing waits. All \(n) panes are quiet."
            }
        } else {
            var lines = [rows.count == 1 ? "One pane waits." : "\(rows.count) panes wait."]
            lines += rows.prefix(Speech.maxNew).map { Speech.line($0, withText: withText) }
            let more = rows.count - Speech.maxNew
            if more > 0 { lines.append(more == 1 ? "And one more." : "And \(more) more.") }
            said = lines.joined(separator: " ")
        }
        return said + asOf(board, now, fresh)
    }

    /// "How is ‹pane›": what one row is doing, a question with its choices.
    public static func pane(_ row: Row, in board: Board, now: Int64, fresh: Bool, withText: Bool) -> String {
        if let problem = problem(board, now: now, fresh: fresh, connected: true) { return problem }
        let said: String
        switch row.status {
        case .waiting: said = Speech.line(row, withText: withText)
        case .working: said = "\(name(row)) is working."
        case .later: said = "\(name(row)) is parked for later."
        case .done, .quiet: said = "\(name(row)) is quiet."
        }
        return said + asOf(board, now, fresh)
    }

    /// What is asked before a voice answer is sent.
    public static func confirm(_ row: Row, choice: String) -> String {
        "Answer \(name(row)) with \(Speech.plain(choice, max: Input.maxChoice))?"
    }
}
