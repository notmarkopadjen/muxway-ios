import MuxwayClient
import MuxwayProtocol
import SwiftUI

/// A pane's state as the web client draws it (core `docs/ui-guideline.md` §1.2, `Lens.tsx`):
/// a turning ring while it works, a filled chip while it waits (the kind's glyph in the ground's
/// colour on the theme's bright ink, its glow breathing), the check in an outlined chip for a
/// turn that ended, the moon for a parked pane, and for a quiet one its place kept empty, so
/// names line up. The ring turns once in 1.6 s and the glow breathes, unless motion is reduced
/// or the effects setting is off. Hidden from VoiceOver: every place that shows it speaks the
/// state's word.
struct StatusMark: View {
    let status: Lens.Status
    let kind: String?
    /// The cell's side, in points; the glyph is drawn to fit it.
    var size: CGFloat = 16
    /// Drawn on an inverted row (the focused one): the ground's colour for the ink.
    var inverted = false
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var moving: Bool { model.settings.effects && !reduceMotion }

    var body: some View {
        let ink = inverted ? theme.bg : theme.ink
        Group {
            switch status {
            case .working:
                WorkingRing(color: ink, width: max(size / 8, 1.5), moving: moving).padding(size * 0.1)
            case .waiting:
                WaitingChip(glyph: Lens.glyph(status, kind) ?? "!", size: size,
                            chip: inverted ? theme.bg : theme.bright, letter: inverted ? theme.ink : theme.bg, moving: moving)
            case .done:
                Text("✓").font(Term.ui(size * 0.7, bold: true)).foregroundStyle(ink)
                    .frame(width: size, height: size)
                    .overlay(Rectangle().stroke(ink, lineWidth: 1))
            case .later:
                Text("☾").font(Term.ui(size * 0.8, bold: true)).foregroundStyle(inverted ? theme.bg : theme.dim)
            case .quiet:
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Three quarters of a circle, turning (the web's dash of 33 in 44).
private struct WorkingRing: View {
    let color: Color
    let width: CGFloat
    let moving: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { t in
            let turn = moving ? t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6 : 0
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(color, style: StrokeStyle(lineWidth: width))
                .rotationEffect(.degrees(turn * 360))
        }
    }
}

/// A waiting pane's chip, its glow breathing once in a second and a half.
private struct WaitingChip: View {
    let glyph: String
    let size: CGFloat
    let chip: Color
    let letter: Color
    let moving: Bool
    @State private var lit = false

    var body: some View {
        Text(glyph).font(Term.ui(size * 0.72, bold: true)).foregroundStyle(letter)
            .frame(width: size, height: size)
            .background(chip)
            .shadow(color: chip.opacity(lit ? 0.9 : 0.35), radius: lit ? size * 0.45 : size * 0.15)
            .onAppear {
                guard moving else { return }
                withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) { lit = true }
            }
    }
}
