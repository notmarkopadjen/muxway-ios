import Foundation

/// The family's three themes as numbers, from the core's `docs/ui-guideline.md` 1.5. The app
/// turns them into colours; they live here so the contrast of every text pair is a unit test
/// that runs wherever the package does.
public struct ThemeTokens: Equatable, Sendable {
    public let name: String
    /// 0xRRGGBB.
    public let background: UInt32
    public let panel: UInt32
    public let ink: UInt32
    /// The guideline's dim, for marks and rules.
    public let dim: UInt32
    /// Dim for text. The guideline's dim is 4.46:1 on amber's background and 4.34:1 on paper's
    /// panel, under the 4.5:1 this client owes; text takes the same hue lifted just over the line
    /// (amber `#a87100`, paper `#566656`; green's own passes).
    public let dimText: UInt32
    /// Rules and frames only, never text: it is under 4.5:1 on purpose.
    public let faint: UInt32
    public let alert: UInt32
    /// A waiting pane's name.
    public let bright: UInt32
    public let claude: UInt32
    public let talk: UInt32
    /// The watch's attention hue (the guideline's exception for the wrist).
    public let watchAttention: UInt32
    public let dark: Bool

    public static let amber = ThemeTokens(name: "amber", background: 0x0a0603, panel: 0x140b05, ink: 0xffb000, dim: 0xa06c00, dimText: 0xa87100,
                                          faint: 0x4a3200, alert: 0xff3b3b, bright: 0xfff3c4, claude: 0xd97757, talk: 0xff5c3a,
                                          watchAttention: 0xffd36b, dark: true)
    public static let green = ThemeTokens(name: "green", background: 0x050806, panel: 0x0a120c, ink: 0x39ff14, dim: 0x1f8f14, dimText: 0x1f8f14,
                                          faint: 0x0f4a0c, alert: 0xff3b3b, bright: 0xe9ffe0, claude: 0xd97757, talk: 0xff6b5e,
                                          watchAttention: 0xffb000, dark: true)
    public static let paper = ThemeTokens(name: "paper", background: 0xf1ead8, panel: 0xe8dfc8, ink: 0x1f2a1f, dim: 0x5a6a5a, dimText: 0x566656,
                                          faint: 0xb9b39f, alert: 0xa3161b, bright: 0x000000, claude: 0xd97757, talk: 0xb4301e,
                                          watchAttention: 0x9a5b00, dark: false)

    /// In the order every client cycles them; amber is the default.
    public static let all: [ThemeTokens] = [.amber, .green, .paper]

    public static func named(_ name: String) -> ThemeTokens { all.first { $0.name == name } ?? .amber }

    /// Every pair of text colour and ground the app draws text in: name, text, ground.
    /// `claude` is a mark (a shape), not text, and `faint` is rules only, so neither is here.
    public var textPairs: [(name: String, text: UInt32, ground: UInt32)] {
        [
            ("ink on background", ink, background), ("ink on panel", ink, panel),
            ("dim on background", dimText, background), ("dim on panel", dimText, panel),
            ("bright on background", bright, background), ("bright on panel", bright, panel),
            ("alert on background", alert, background), ("alert on panel", alert, panel),
            ("talk on background", talk, background),
            // A selected cell of a bar and the send button are inverted: the ground's colour on the ink.
            ("background on ink", background, ink),
        ]
    }

    /// The ink a directory's path is written in on this theme's ground: the directory's hue
    /// (`Colours`, by name) where it meets 4.5:1 there, else the theme's ink, since a path is
    /// text. The mark `▌` is a mark and keeps the hue. Nil for a word that is no name.
    public func directoryInk(_ name: String?) -> UInt32? {
        guard let rgb = Colours.rgb(name, paper: !dark) else { return nil }
        let hue = UInt32(truncatingIfNeeded: rgb)
        return ThemeTokens.contrast(hue, background) >= 4.5 ? hue : ink
    }

    /// WCAG 2 relative luminance of 0xRRGGBB.
    public static func luminance(_ rgb: UInt32) -> Double {
        func channel(_ v: UInt32) -> Double {
            let c = Double(v & 0xff) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(rgb >> 16) + 0.7152 * channel(rgb >> 8) + 0.0722 * channel(rgb)
    }

    /// WCAG 2 contrast ratio, 1 to 21.
    public static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
