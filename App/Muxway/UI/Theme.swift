import MuxwayProtocol
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

/// One of the family's three themes as colours. The numbers are `ThemeTokens` in the protocol
/// package, where the contrast of every text pair is tested.
struct Theme: Equatable {
    let tokens: ThemeTokens
    /// With Increase Contrast on, dim text takes the ink.
    var highContrast = false

    var name: String { tokens.name }
    var bg: Color { Color(hex: tokens.background) }
    var panel: Color { Color(hex: tokens.panel) }
    var ink: Color { Color(hex: tokens.ink) }
    /// Dim text: the guideline's dim lifted to 4.5:1.
    var dim: Color { Color(hex: highContrast ? tokens.ink : tokens.dimText) }
    /// Rules and frames.
    var rule: Color { Color(hex: highContrast ? tokens.ink : tokens.dim) }
    var faint: Color { Color(hex: tokens.faint) }
    var alert: Color { Color(hex: tokens.alert) }
    /// What waits: the theme's own brightest ink, never another theme's colour.
    var bright: Color { Color(hex: tokens.bright) }
    var claude: Color { Color(hex: tokens.claude) }
    var talk: Color { Color(hex: tokens.talk) }
    var scheme: ColorScheme { tokens.dark ? .dark : .light }

    static func named(_ name: String) -> Theme { Theme(tokens: ThemeTokens.named(name)) }

    /// The key and command rows' group tints, the web's per theme.
    func tint(_ group: Input.Group) -> Color {
        switch (group, tokens.dark) {
        case (.edit, _): return ink
        case (.nav, true): return Color(hex: 0x3ad6ff)
        case (.nav, false): return Color(hex: 0x0b4f8a)
        case (.ctrl, true): return Color(hex: 0xff7a1a)
        case (.ctrl, false): return Color(hex: 0x9a5b00)
        case (.fn, true): return Color(hex: 0xc68cff)
        case (.fn, false): return Color(hex: 0x5b2d8a)
        }
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.named("amber")
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// The terminal faces. Chrome is Menlo, which the system carries with a bold; pane content is
/// the bundled DejaVu Sans Mono (the same advance as Menlo, so a bold cell keeps its column),
/// whose box drawing, block and symbol glyphs line up row to row.
enum Term {
    static let bodyFace = "DejaVuSansMono"
    static let uiFace = "Menlo-Regular"
    static let uiBold = "Menlo-Bold"

    /// A chrome font that grows with Dynamic Type from `size` at the default setting.
    static func ui(_ size: CGFloat, bold: Bool = false, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(bold ? uiBold : uiFace, size: size, relativeTo: style)
    }

    /// Pane content at an exact size: the cell is measured from it, so it does not scale by itself;
    /// the *text* setting and the system's text size are folded into `size` by the caller.
    static func body(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? uiBold : bodyFace, fixedSize: size)
    }

    /// A cell of the body face at `size`: DejaVu Sans Mono's advance is 1233/2048 em, its line 1.17 em.
    static func cell(_ size: CGFloat) -> CGSize {
        CGSize(width: size * 1233 / 2048, height: (size * 1.17).rounded(.up))
    }
}
