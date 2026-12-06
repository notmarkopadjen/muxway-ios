import Foundation

/// This client's label for the fits it sends, which the other clients show as *held by phone ·
/// iPhone Duo*: the device's model as the system names it, kept to what the hub takes (printable,
/// no blank at either end, `max` characters) and to ASCII, so every client's font has it; "phone"
/// when nothing is left.
public enum Label {
    public static let max = 32
    private static let blanks = Rx("\\s+")

    public static func of(_ model: String?, fallback: String = "phone") -> String {
        let spaced = blanks.replace(model ?? "", with: " ")
        let ascii = String(String.UnicodeScalarView(spaced.unicodeScalars.filter { $0.value >= 0x20 && $0.value <= 0x7e }))
        let kept = String(ascii.trimmingCharacters(in: .whitespaces).prefix(max)).trimmingCharacters(in: .whitespaces)
        return kept.isEmpty ? fallback : kept
    }
}
