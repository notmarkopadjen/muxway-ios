import MuxwayClient
import MuxwayProtocol
import SwiftUI

/// The xterm palette, with the sixteen base colours chosen per theme so that each stays
/// readable on the theme's ground.
enum TermPalette {
    private static let dark: [UInt32] = [
        0x1c1c1c, 0xe05a4f, 0x7fd45a, 0xe6c84a, 0x5aa9ff, 0xc68cff, 0x3ad6ff, 0xd0d0d0,
        0x6c6c6c, 0xff6e67, 0xa8e6a0, 0xffd36b, 0x7ab8ff, 0xe0a8ff, 0x8ae8ff, 0xffffff,
    ]
    private static let light: [UInt32] = [
        0x000000, 0xa3161b, 0x0b5d1e, 0x8a6b00, 0x0b4f8a, 0x5b2d8a, 0x0b5f73, 0x5a6a5a,
        0x3a3a3a, 0xa3161b, 0x0b5d2a, 0x9a5b00, 0x33408f, 0x8a2a7a, 0x0a5f55, 0x1f2a1f,
    ]

    static func rgb(_ index: Int, dark isDark: Bool) -> UInt32 {
        let i = min(max(index, 0), 255)
        if i < 16 { return (isDark ? dark : light)[i] }
        if i < 232 {
            let n = i - 16
            let steps: [UInt32] = [0, 95, 135, 175, 215, 255]
            return steps[n / 36] << 16 | steps[(n / 6) % 6] << 8 | steps[n % 6]
        }
        let g = UInt32(8 + (i - 232) * 10)
        return g << 16 | g << 8 | g
    }

    /// A span's colour: nil for the terminal's default.
    static func color(_ value: Int, _ theme: Theme) -> Color? {
        if value == Ansi.default { return nil }
        if value & Ansi.rgb != 0 { return Color(hex: UInt32(truncatingIfNeeded: value & 0xffffff)) }
        return Color(hex: rgb(value, dark: theme.tokens.dark))
    }
}

/// Rows of a pane as attributed text, made once per frame of content.
@MainActor
final class RowCache {
    private var key = ""
    private var rows: [AttributedString] = []
    private(set) var plain: [String] = []

    func rows(_ content: String, cols: Int, size: CGFloat, theme: Theme, cursor: (x: Int, y: Int)?, screenRows: Int) -> [AttributedString] {
        let k = "\(content.hashValue) \(content.utf8.count) \(cols) \(size) \(theme.name) \(theme.highContrast) \(cursor?.x ?? 0),\(cursor?.y ?? 0) \(screenRows)"
        if k == key { return rows }
        key = k
        let spans = Ansi.rows(content, cols: cols)
        let cursorRow = cursor.map { spans.count - screenRows + $0.y - 1 }
        var out: [AttributedString] = []
        var text: [String] = []
        out.reserveCapacity(spans.count)
        for (i, row) in spans.enumerated() {
            var line = AttributedString()
            var flat = ""
            for span in row {
                var a = AttributedString(span.text)
                let st = span.style
                var fg = TermPalette.color(st.fg, theme) ?? theme.ink
                var bg = TermPalette.color(st.bg, theme)
                if st.inverse { let f = fg; fg = bg ?? theme.bg; bg = f }
                if st.dim && TermPalette.color(st.fg, theme) == nil { fg = theme.dim }
                a.font = Term.body(size, bold: st.bold)
                a.foregroundColor = fg
                if let bg { a.backgroundColor = bg }
                if st.underline || st.href != nil { a.underlineStyle = .single }
                if let href = st.href, let target = Ansi.target(href), let url = URL(string: target) { a.link = url }
                line.append(a)
                flat += span.text
            }
            if let cursorRow, i == cursorRow, let c = cursor {
                // The cursor's cell inverted; a cell past the row's end is a block of its own.
                let pad = max(0, c.x - flat.count)
                if pad > 0 { var p = AttributedString(String(repeating: " ", count: pad)); p.font = Term.body(size); line.append(p) }
                let chars = line.characters
                if let at = chars.index(chars.startIndex, offsetBy: c.x - 1, limitedBy: chars.endIndex), at < chars.endIndex {
                    let next = chars.index(after: at)
                    line[at..<next].backgroundColor = theme.ink
                    line[at..<next].foregroundColor = theme.bg
                }
            }
            if line.characters.isEmpty { var blank = AttributedString(" "); blank.font = Term.body(size); line = blank }
            out.append(line)
            text.append(flat)
        }
        rows = out
        plain = text
        return out
    }
}

/// A pane's body: its rows in the terminal face, the bottom in sight, scrolling back through
/// what was read. It reports the cells it has room for, where a tap landed, and, in a pane whose
/// program has the mouse, a vertical drag as wheel notches.
struct TerminalView: View {
    let state: PaneState
    /// The size the rows are drawn at, and the size a fit is measured at.
    let drawSize: CGFloat
    let cellSize: CGFloat
    /// Cut rows at these columns; 0 leaves them (the tile clips).
    let cols: Int
    let showCursor: Bool
    let measure: Bool
    /// A vertical drag is the program's wheel (`Wheel.drags`): the body does not scroll itself.
    var wheel = false
    var onMeasure: (Int, Int) -> Void = { _, _ in }
    /// The cell a tap landed on, 1-based; a row below 1 is above the pane's screen (history, or
    /// the blank above a short screen).
    var onTap: (Int, Int) -> Void = { _, _ in }
    /// Wheel notches: up (the finger went down), how many, at the cell under the finger.
    var onWheel: (Bool, Int, Int, Int) -> Void = { _, _, _, _ in }
    @Environment(\.theme) private var theme
    @State private var cache = RowCache()
    @State private var drag: WheelDrag?

    var body: some View {
        GeometryReader { g in
            let pane = state.pane
            let screen = max((pane?.height ?? 0) - state.trimmed, 0)
            let cursor: (x: Int, y: Int)? = showCursor && (pane?.cursorX ?? 0) > 0 && (pane?.cursorY ?? 0) > 0 && (pane?.cursorY ?? 0) <= screen
                ? (pane!.cursorX, pane!.cursorY) : nil
            let rows = cache.rows(state.content, cols: cols, size: drawSize, theme: theme, cursor: cursor, screenRows: screen)
            let cell = Term.cell(drawSize)
            let cursorIndex = cursor.map { rows.count - screen + $0.y - 1 }
            // The rows stand at the bottom of a body at least as tall as the view, so the blank
            // above a short screen is the body's too: a tap there is a tap on the pane (it puts
            // the keyboard away), and a drag there turns the wheel.
            let blank = max(0, g.size.height - CGFloat(rows.count) * cell.height)
            // The cell at a point of the body: the last `screen` rows are the pane's own.
            let cellAt = { (at: CGPoint) -> (col: Int, row: Int) in
                let index = Int(((at.y - blank) / cell.height).rounded(.down))
                return (Int(((at.x - TerminalView.inset) / cell.width).rounded(.down)) + 1, index - (rows.count - screen) + 1)
            }
            // The cell at a point of the view itself, counted from its bottom, where the last row
            // stands: what a drag reads, in the view's own space, which does not move with the rows.
            let cellInView = { (at: CGPoint) -> (col: Int, row: Int) in
                let fromBottom = Int(((g.size.height - at.y) / cell.height).rounded(.down))
                return (Int(((at.x - TerminalView.inset) / cell.width).rounded(.down)) + 1, screen - fromBottom)
            }
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows.indices, id: \.self) { i in
                        Text(rows[i])
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(height: cell.height, alignment: .leading)
                            // For the UI tests alone (`-debugRegions YES`, a debug build): where the
                            // cursor's row is, drawn as an element of its own below.
                            .anchorPreference(key: CursorRowAnchor.self, value: .bounds) { DebugRegions.on && i == cursorIndex ? $0 : nil }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, TerminalView.inset)
                .frame(minHeight: g.size.height, alignment: .bottom)
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { at in
                    let c = cellAt(at)
                    onTap(c.col, c.row)
                }
                // In a pane whose program has the mouse a vertical drag is its wheel, a notch per
                // row of travel at the cell under the finger (`WheelDrag`); a sideways one is left
                // to the swipe between panes. Elsewhere the gesture is off and the rows scroll.
                .simultaneousGesture(DragGesture(minimumDistance: Wheel.slop, coordinateSpace: .named(TerminalView.space))
                    .onChanged { d in
                        var w = drag ?? WheelDrag(row: Double(cell.height))
                        let n = w.moved(dx: Double(d.translation.width), dy: Double(d.translation.height))
                        drag = w
                        guard n != 0, let pane else { return }
                        let c = cellInView(d.location)
                        onWheel(n > 0, abs(n), min(max(c.col, 1), max(pane.width, 1)), min(max(c.row, 1), max(pane.height, 1)))
                    }
                    .onEnded { _ in drag = nil },
                    including: wheel ? .all : .subviews)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDisabled(wheel)
            .coordinateSpace(.named(TerminalView.space))
            .scrollIndicators(.hidden)
            // Dragging the rows down takes the keyboard down with them.
            .scrollDismissesKeyboard(.interactively)
            .clipped()
            // The fit is asked for in whole points, from the size when it changes (onGeometryChange)
            // and from the cell size and the switch when those do. One onChange of all three, the
            // size read in this GeometryReader, ran again with the layout the fit changed:
            // "onChange(of: MeasureKey) action tried to update multiple times per frame" (2026-12-08).
            .onGeometryChange(for: CGSize.self) { p in TerminalView.whole(p.size) } action: { size in
                report(size)
            }
            .onChange(of: Measuring(cell: cellSize, on: measure), initial: true) { _, _ in report(TerminalView.whole(g.size)) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Pane content")
            .accessibilityValue(cache.plain.suffix(12).joined(separator: "\n"))
            .accessibilityIdentifier("pane.content")
            // Outside the body's one element, which hides everything inside it from a test.
            .overlayPreferenceValue(CursorRowAnchor.self) { anchor in
                if let anchor {
                    GeometryReader { p in
                        let r = p[anchor]
                        Color.clear
                            .frame(width: max(r.width, 1), height: max(r.height, 1))
                            .offset(x: r.minX, y: r.minY)
                            .allowsHitTesting(false)
                            .accessibilityElement()
                            .accessibilityIdentifier("debug.cursorRow")
                    }
                }
            }
        }
    }

    static let inset: CGFloat = 4
    /// The view's own space, for a drag: the rows' space would move under the finger if they did.
    private static let space = "terminal.view"

    private struct Measuring: Equatable {
        var cell: CGFloat
        var on: Bool
    }

    static func whole(_ s: CGSize) -> CGSize { CGSize(width: s.width.rounded(.down), height: s.height.rounded(.down)) }

    /// The columns and rows that fit `size` at the cell size, for a fit.
    private func report(_ size: CGSize) {
        guard measure, size.width > 0, size.height > 0 else { return }
        let c = Term.cell(cellSize)
        onMeasure(Int((size.width - 2 * TerminalView.inset) / c.width), Int(size.height / c.height))
    }
}

/// The cursor's row in a pane's body, for the UI tests' `debug.cursorRow` alone.
private struct CursorRowAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}
