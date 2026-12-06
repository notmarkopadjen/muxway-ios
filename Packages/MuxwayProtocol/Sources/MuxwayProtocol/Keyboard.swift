import Foundation

/// The keyboard: a big terminal board of the old kind, every key a terminal can carry, sent one
/// tap at a time; the web client has the same board. Caps sit on a grid of quarter units; a press
/// turns into text or a key name of the protocol's grammar.
public enum Keyboard {
    public enum Mod: Equatable, Hashable, Sendable, CaseIterable { case c, m, s }
    public enum Latch: Equatable, Hashable, Sendable { case off, once, lock }

    public enum Act: Equatable, Hashable, Sendable {
        case ch(c: Character, up: Character)
        case named(name: String, shift: Bool = false)
        case kp(kp: String, nav: String? = nil)
        case chord(key: String)
        case modKey(m: Mod)
        case caps
        case num
    }

    public struct Cap: Equatable, Hashable, Sendable {
        public var label: String
        public var up: String?
        public var act: Act
        public var x: Double
        public var y: Double
        public var w: Double
        public var h: Double
        public var title: String?
        public init(label: String, up: String?, act: Act, x: Double, y: Double, w: Double, h: Double = 1, title: String? = nil) {
            self.label = label; self.up = up; self.act = act; self.x = x; self.y = y; self.w = w; self.h = h; self.title = title
        }
    }

    public struct State: Equatable, Hashable, Sendable {
        public var mods: [Mod: Latch]
        public var caps: Bool
        public var num: Bool
        public init(mods: [Mod: Latch] = Dictionary(uniqueKeysWithValues: Mod.allCases.map { ($0, Latch.off) }), caps: Bool = false, num: Bool = true) {
            self.mods = mods; self.caps = caps; self.num = num
        }
    }

    public enum Send: Equatable, Hashable, Sendable {
        case text(text: String)
        case key(name: String)
    }

    public struct Result: Equatable, Hashable, Sendable {
        public var state: State
        public var send: Send?
        public var refuse: String?
        public init(state: State, send: Send? = nil, refuse: String? = nil) {
            self.state = state; self.send = send; self.refuse = refuse
        }
    }

    /// What a tap sends, and the board after it: a latched modifier lets go after one key.
    public static func press(_ a: Act, s: State, grammar: Bool) -> Result {
        switch a {
        case .modKey(let m):
            var next = s
            next.mods[m] = s.mods[m] == .off ? .once : .off
            return Result(state: next)
        case .caps:
            var next = s
            next.caps = !s.caps
            return Result(state: next)
        case .num:
            var next = s
            next.num = !s.num
            return Result(state: next)
        default: break
        }
        let c = s.mods[.c] != .off
        let m = s.mods[.m] != .off
        let sh = s.mods[.s] != .off
        var after = s
        after.mods = s.mods.mapValues { $0 == .lock ? .lock : .off }
        func prefix(_ shift: Bool) -> String { (c ? "C-" : "") + (m ? "M-" : "") + (shift ? "S-" : "") }
        let send: Send
        switch a {
        case .ch(let ch, let up):
            if c || m {
                if ch == ";" { return Result(state: after, refuse: "Ctrl or Alt with ; cannot reach a pane") }
                send = .key(name: prefix(false) + String(ch))
            } else {
                let upper = ("a"..."z").contains(ch) ? sh != s.caps : sh
                send = .text(text: String(upper ? up : ch))
            }
        case .chord(let key):
            send = .key(name: key)
        case .kp(let kp, let nav):
            send = .key(name: prefix(sh) + (s.num ? kp : nav ?? kp))
        case .named(let name, let shifted):
            let shift = sh || shifted
            send = .key(name: name == "Tab" && shift && !c && !m ? "BTab" : prefix(shift) + name)
        case .modKey, .caps, .num:
            return Result(state: s)
        }
        if !grammar, case .key(let name) = send, !Input.oldKeys.contains(name) {
            return Result(state: after, refuse: "This host's agent is older and takes only the key row's keys")
        }
        return Result(state: after, send: send)
    }

    /// Whether a cap needs the grammar, to be dimmed on an older host.
    public static func needsGrammar(_ cap: Cap) -> Bool {
        switch cap.act {
        case .modKey(let m): return m != .s
        case .kp: return true
        case .named(_, let shift): return shift
        default: return false
        }
    }

    private static let main = 2.5
    private static let nav = main + 15.5
    private static let pad = nav + 3.5
    public static let width = pad + 4
    public static let height = 7.5

    private final class Row {
        var x: Double
        let y: Double
        var out: [Cap] = []

        init(_ x: Double, _ y: Double) { self.x = x; self.y = y }

        func add(_ label: String, _ act: Act, _ w: Double = 1, up: String? = nil, h: Double = 1) {
            out.append(Cap(label: label, up: up, act: act, x: x, y: y, w: w, h: h)); x += w
        }

        func ch(_ c: Character, _ up: Character, _ w: Double = 1) {
            if ("a"..."z").contains(c) { add(String(up), .ch(c: c, up: up), w) } else { add(String(c), .ch(c: c, up: up), w, up: String(up)) }
        }

        func letters(_ s: String) { for c in s { ch(c, Character(String(c).uppercased())) } }

        func nm(_ label: String, _ name: String, _ w: Double = 1) { add(label, .named(name: name), w) }

        func kp(_ k: String, _ nav: String? = nil, _ w: Double = 1) { add(k, .kp(kp: "KP\(k)", nav: nav), w) }

        func gap(_ w: Double) { x += w }

        func fkeys(_ from: Int) {
            for g in 0...2 {
                for i in 0...3 {
                    let n = from + g * 4 + i
                    if n > 12 { add("F\(n)", .named(name: "F\(n - 12)", shift: true)) } else { nm("F\(n)", "F\(n)") }
                }
                if g < 2 { gap(0.5) }
            }
        }
    }

    private static func row(_ x: Double, _ y: Double, _ f: (Row) -> Void) -> [Cap] {
        let r = Row(x, y)
        f(r)
        return r.out
    }

    private static let chords: [(label: String, key: String, title: String)] = [
        ("Attn", "C-c", "interrupt (Ctrl+C)"), ("Clr", "C-l", "clear the screen (Ctrl+L)"),
        ("EOF", "C-d", "end of input (Ctrl+D)"), ("Susp", "C-z", "suspend (Ctrl+Z)"),
        ("Kill", "C-u", "kill the line (Ctrl+U)"), ("Word", "C-w", "rub out a word (Ctrl+W)"),
        ("Home", "C-a", "start of the line (Ctrl+A)"), ("End", "C-e", "end of the line (Ctrl+E)"),
        ("Rev", "C-r", "search the history (Ctrl+R)"), ("Back", "BTab", "back tab (Shift+Tab)"),
    ]

    public static let caps: [Cap] = {
        var all: [Cap] = []
        all += row(main + 2, 0) { $0.fkeys(13) }
        all += row(main, 1) { $0.nm("Esc", "Escape"); $0.gap(1); $0.fkeys(1) }
        for (i, chord) in chords.enumerated() {
            all.append(Cap(label: chord.label, up: nil, act: .chord(key: chord.key), x: Double(i % 2), y: 2.5 + Double(i / 2), w: 1, title: chord.title))
        }
        all += row(main, 2.5) { r in
            for (c, u) in zip("`1234567890-=", "~!@#$%^&*()_+") { r.ch(c, u) }
            r.nm("⌫", "BSpace", 2)
        }
        all += row(main, 3.5) { r in
            r.nm("Tab ⇥", "Tab", 1.5); r.letters("qwertyuiop")
            r.ch("[", "{"); r.ch("]", "}"); r.ch("\\", "|", 1.5)
        }
        all += row(main, 4.5) { r in
            r.add("Caps", .caps, 1.75); r.letters("asdfghjkl")
            r.ch(";", ":"); r.ch("'", "\""); r.nm("Enter ⏎", "Enter", 2.25)
        }
        all += row(main, 5.5) { r in
            r.add("⇧ Shift", .modKey(m: .s), 2.25); r.letters("zxcvbnm")
            r.ch(",", "<"); r.ch(".", ">"); r.ch("/", "?"); r.add("⇧ Shift", .modKey(m: .s), 2.75)
        }
        all += row(main, 6.5) { r in
            r.add("Ctrl", .modKey(m: .c), 1.5); r.add("Alt", .modKey(m: .m), 1.5); r.nm("Space", "Space", 9)
            r.add("Alt", .modKey(m: .m), 1.5); r.add("Ctrl", .modKey(m: .c), 1.5)
        }
        all += row(nav, 2.5) { $0.nm("Ins", "Insert"); $0.nm("Home", "Home"); $0.nm("PgUp", "PageUp") }
        all += row(nav, 3.5) { $0.nm("Del", "Delete"); $0.nm("End", "End"); $0.nm("PgDn", "PageDown") }
        all += row(nav + 1, 5.5) { $0.nm("↑", "Up") }
        all += row(nav, 6.5) { $0.nm("←", "Left"); $0.nm("↓", "Down"); $0.nm("→", "Right") }
        all += row(pad, 2.5) { $0.add("Num", .num); $0.kp("/"); $0.kp("*"); $0.kp("-") }
        all += row(pad, 3.5) { $0.kp("7", "Home"); $0.kp("8", "Up"); $0.kp("9", "PageUp") }
        all += row(pad, 4.5) { $0.kp("4", "Left"); $0.kp("5"); $0.kp("6", "Right") }
        all += row(pad, 5.5) { $0.kp("1", "End"); $0.kp("2", "Down"); $0.kp("3", "PageDown") }
        all += row(pad, 6.5) { $0.kp("0", "Insert", 2); $0.kp(".", "Delete") }
        all.append(Cap(label: "+", up: nil, act: .kp(kp: "KP+"), x: pad + 3, y: 3.5, w: 1, h: 2))
        all.append(Cap(label: "Ent", up: nil, act: .kp(kp: "KPEnter"), x: pad + 3, y: 5.5, w: 1, h: 2))
        return all
    }()
}
