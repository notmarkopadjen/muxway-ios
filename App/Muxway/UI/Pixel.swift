import SwiftUI

/// The pixel face for headings: 5 by 7, drawn here, so there is no font file to trust for it.
/// A glyph the face lacks is drawn as a box.
enum PixelFont {
    static let rows: [Character: String] = [
        "A": ".###.#...##...#######...##...##...#", "B": "####.#...##...#####.#...##...#####.",
        "C": ".###.#...##....#....#....#...#.###.", "D": "####.#...##...##...##...##...#####.",
        "E": "######....#....####.#....#....#####", "F": "######....#....####.#....#....#....",
        "G": ".###.#...##....#.####...##...#.###.", "H": "#...##...##...#######...##...##...#",
        "I": ".###...#....#....#....#....#...###.", "J": "..###...#....#....#....#.#..#..##..",
        "K": "#...##..#.#.#..##...#.#..#..#.#...#", "L": "#....#....#....#....#....#....#####",
        "M": "#...###.###.#.##.#.##...##...##...#", "N": "#...###..##.#.##..###...##...##...#",
        "O": ".###.#...##...##...##...##...#.###.", "P": "####.#...##...#####.#....#....#....",
        "Q": ".###.#...##...##...##.#.##..#..##.#", "R": "####.#...##...#####.#.#..#..#.#...#",
        "S": ".#####....#.....###.....#....#####.", "T": "#####..#....#....#....#....#....#..",
        "U": "#...##...##...##...##...##...#.###.", "V": "#...##...##...##...##...#.#.#...#..",
        "W": "#...##...##...##.#.##.#.###.###...#", "X": "#...##...#.#.#...#...#.#.#...##...#",
        "Y": "#...##...#.#.#...#....#....#....#..", "Z": "#####....#...#...#...#...#....#####",
        "0": ".###.#...##..###.#.###..##...#.###.", "1": "..#...##....#....#....#....#...###.",
        "2": ".###.#...#....#...#...#...#...#####", "3": "####.....#....#.###.....#....#####.",
        "4": "...#...##..#.#.#..#.#####...#....#.", "5": "######....####.....#....##...#.###.",
        "6": ".###.#....#....####.#...##...#.###.", "7": "#####....#...#...#...#....#....#...",
        "8": ".###.#...##...#.###.#...##...#.###.", "9": ".###.#...##...#.####....#....#.###.",
        "-": "...............#####...............", ".": "................................#..",
        ":": ".......#...................#.......", "/": "....#....#...#...#...#...#....#....",
        "_": "..............................#####", ">": "#.....#.....#.....#...#...#...#....",
        "?": ".###.#...#....#...#...#.........#..", " ": "...................................",
        "#": ".#.#..#.#.#####.#.#.#####.#.#..#.#.", "~": "...........#...#.#.#...#...........",
        "@": ".###.#...##.####.#.##.###....#.###.", "!": "..#....#....#....#....#.........#..",
        "+": ".......#....#..#####..#....#.......", "*": ".....#.#.#.###.#####.###.#.#.#.....",
    ]

    static func bits(_ c: Character) -> [Bool] {
        let s = rows[c] ?? "######...##...##...##...##...######"
        return s.map { $0 == "#" }
    }
}

/// A heading in the pixel face. It grows with Dynamic Type through its pixel size, and at the
/// accessibility sizes gives way to the bold terminal face, which wraps where a canvas cannot.
struct PixelText: View {
    let text: String
    var px: CGFloat = 2
    var color: Color?
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var scale: CGFloat = 1

    var body: some View {
        if typeSize.isAccessibilitySize {
            Text(text.uppercased()).font(Term.ui(15, bold: true, relativeTo: .headline)).foregroundStyle(color ?? theme.ink)
                .accessibilityAddTraits(.isHeader)
        } else {
            let chars = Array(text.uppercased())
            let p = (px * scale).rounded()
            let ink = color ?? theme.ink
            Canvas { ctx, _ in
                for (i, ch) in chars.enumerated() {
                    let g = PixelFont.bits(ch)
                    for r in 0..<7 {
                        for c in 0..<5 where g[r * 5 + c] {
                            ctx.fill(Path(CGRect(x: CGFloat(i * 6 + c) * p, y: CGFloat(r) * p, width: p, height: p)), with: .color(ink))
                        }
                    }
                }
            }
            .frame(width: CGFloat(max(chars.count * 6 - 1, 0)) * p, height: 7 * p)
            .accessibilityElement()
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isHeader)
        }
    }
}

/// A pixel title that gives way where its row is short: the whole title where it fits, else as
/// many of its letters as fit and `..`, never a letter cut in half. Spoken whole.
struct FittingPixelText: View {
    let text: String

    var body: some View {
        let chars = Array(text)
        ViewThatFits(in: .horizontal) {
            PixelText(text: text)
            ForEach(Array(stride(from: chars.count - 1, through: 1, by: -1)), id: \.self) { n in
                PixelText(text: String(chars.prefix(n)) + "..")
            }
            PixelText(text: "..")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
    }
}

/// `┌─ TITLE ───────────`: a pixel heading on a box-drawing rule.
struct RuleHeading: View {
    let title: String
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 6) {
            Text("┌─").font(Term.ui(13)).foregroundStyle(theme.rule).accessibilityHidden(true)
            PixelText(text: title)
            Rectangle().fill(theme.rule).frame(height: 1).frame(maxWidth: .infinity).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }
}

/// A square button in the content: `[send]`, a key, a choice. Inverted when filled, and while pressed.
struct BracketButtonStyle: ButtonStyle {
    var filled = false
    var size: CGFloat = 13
    var tint: Color?
    /// The label's least width and the frame's least height: the key row's keys are all as
    /// wide as `^C` at least, so an arrow is as easy to press as any other key.
    var minWidth: CGFloat = 0
    var minHeight: CGFloat = 30
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let ink = enabled ? (tint ?? theme.ink) : theme.dim
        let on = filled != configuration.isPressed
        configuration.label
            .font(Term.ui(size, bold: true))
            .frame(minWidth: minWidth)
            .foregroundStyle(on ? theme.bg : ink)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(minHeight: minHeight)
            .background(on ? ink : theme.bg)
            .overlay(Rectangle().stroke(ink, lineWidth: 1))
            // The frame is the look; the target is 44 pt whatever the frame.
            .contentShape(Rectangle().inset(by: -7))
    }
}

/// `[x]` and `[ ]` in place of the system's switch, the whole row the target.
struct RetroToggleStyle: ToggleStyle {
    @Environment(\.theme) private var theme
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                configuration.label
                Spacer()
                Text(configuration.isOn ? "[x]" : "[ ]").font(Term.ui(15, bold: true)).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "on" : "off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// The bar's icons: drawn on the pixel face's grid, nine by nine, so they read as the headings
/// do. Each is a picture of what the cell does; the cell's label and its spoken name say it in
/// words, so nothing rests on the picture alone.
enum PixelIcon: String, CaseIterable {
    case back, later, next, keys, add, full, arrange, equal, zoom, closeTile, mail, name, share, release, close
    case filter, select, refresh, more, upload, scan, oldest
    case panes, inbox, settings

    var rows: [String] {
        switch self {
        case .back: return [".........", "...#.....", "..##.....", ".########", "#########", ".########", "..##.....", "...#.....", "........."]
        case .later: return ["..###....", ".###.....", "####.....", "###......", "###......", "###......", "####.....", ".###.....", "..###...."]
        case .next: return ["......#..", "#########", "......#..", ".........", ".........", "..#......", "#########", "..#......", "........."]
        case .keys: return ["#########", "#.......#", "#.#.#.#.#", "#.......#", "#.#.#.#.#", "#.......#", "#.#####.#", "#.......#", "#########"]
        case .add: return ["....#....", "....#....", "....#....", "....#....", "#########", "....#....", "....#....", "....#....", "....#...."]
        case .full: return [".........", ".........", "..#...#..", ".#.....#.", "#########", ".#.....#.", "..#...#..", ".........", "........."]
        case .arrange: return ["#########", "#...#...#", "#...#...#", "#...#...#", "#########", "#...#...#", "#...#...#", "#...#...#", "#########"]
        case .equal: return ["#########", "#...#...#", "#...#...#", "#...#...#", "#...#...#", "#...#...#", "#...#...#", "#...#...#", "#########"]
        case .zoom: return ["###...###", "#.......#", "#.......#", "....#....", "...###...", "....#....", "#.......#", "#.......#", "###...###"]
        case .closeTile: return ["#.......#", ".#.....#.", "..#...#..", "...#.#...", "....#....", "...#.#...", "..#...#..", ".#.....#.", "#.......#"]
        case .mail: return [".........", "#########", "##.....##", "#.#...#.#", "#..#.#..#", "#...#...#", "#.......#", "#########", "........."]
        case .name: return ["......##.", ".....#..#", "....#..#.", "...#..#..", "..#..#...", ".#..#....", "#..#.....", "##.......", "###......"]
        case .share: return [".....####", "......###", ".....##.#", "#...##...", "#..##....", "#........", "#........", "#........", "#######.."]
        case .release: return ["####.....", "##.......", "#.#......", "#..#.....", "....#....", ".....#..#", "......#.#", ".......##", ".....####"]
        case .close: return ["..#####..", "#########", ".#.....#.", ".#.#.#.#.", ".#.#.#.#.", ".#.#.#.#.", ".#.#.#.#.", ".#.....#.", "..#####.."]
        case .filter: return ["..###....", ".#...#...", "#.....#..", "#.....#..", "#.....#..", ".#...#...", "..####...", "......##.", ".......##"]
        case .select: return ["#########", "#.......#", "#......##", "#.....#.#", "##...#..#", "#.#.#...#", "#..#....#", "#.......#", "#########"]
        case .refresh: return ["..####.#.", ".#....##.", "#....###.", "#........", "#.......#", "........#", ".###....#", ".##....#.", ".#.####.."]
        case .more: return [".........", ".........", ".........", "##.##.##.", "##.##.##.", ".........", ".........", ".........", "........."]
        case .upload: return ["....#....", "...###...", "..#.#.#..", ".#..#..#.", "....#....", "....#....", "....#....", ".........", "#########"]
        case .scan: return ["###...###", "#.#...#.#", "###...###", ".........", "...#.#...", ".........", "###..#.#.", "#.#...#..", "###..#.##"]
        case .oldest: return ["..#####..", ".#..#..#.", "#...#...#", "#...#...#", "#...###.#", "#.......#", "#.......#", ".#.....#.", "..#####.."]
        case .panes: return ["#########", "#.......#", "#.#.....#", "#..#....#", "#...#...#", "#..#....#", "#.#.###.#", "#.......#", "#########"]
        case .inbox: return [".........", "#.......#", "#.......#", "#.......#", "#.......#", "###...###", "#..###..#", "#.......#", "#########"]
        case .settings: return ["....#....", ".#.###.#.", "..#####..", ".##...##.", "###.#.###", ".##...##.", "..#####..", ".#.###.#.", "....#...."]
        }
    }
}

/// One of the bar's icons, `px` points to a pixel, in the colour the cell gives it (the
/// foreground style: inverted with the cell). Hidden from VoiceOver: the cell speaks.
struct PixelIconView: View {
    let icon: PixelIcon
    var px: CGFloat = 2

    var body: some View {
        let rows = icon.rows
        let w = rows.map(\.count).max() ?? 0
        Canvas { ctx, _ in
            for (r, row) in rows.enumerated() {
                for (c, ch) in row.enumerated() where ch == "#" {
                    ctx.fill(Path(CGRect(x: CGFloat(c) * px, y: CGFloat(r) * px, width: px, height: px)), with: .foreground)
                }
            }
        }
        .frame(width: CGFloat(w) * px, height: CGFloat(rows.count) * px)
        .accessibilityHidden(true)
    }
}
