import Foundation

/// A pane takes a colour from the directory it runs in, worked out from the path alone: one
/// trailing `/` removed unless the path is `/`, FNV-1a over the path's UTF-8 bytes, 32 bit, the
/// entry `hash mod 12` of the table. Nothing is stored for it, so two clients that never met
/// agree. The formula and the table are the core's `docs/ui-guideline.md` §1.5, whose worked
/// examples the tests check. The owner may pin a colour, or `none`, on an exact path: the hub's
/// map (`ColourMap`, `GET /v1/colours`), which wins over the formula.
public enum Colours {
    /// The table, in the order the index runs.
    public static let names = ["gold", "lemon", "lime", "green", "mint", "cyan", "azure", "blue", "violet", "magenta", "pink", "tan"]

    /// A pin that says no colour on a directory the formula would colour.
    public static let none = "none"

    /// The hub keeps at most this many pins, under keys of at most this many bytes.
    public static let maxEntries = 200
    public static let maxPathBytes = 1024

    /// The hues, `0xRRGGBB`: one set for amber and green, the dark set of the same hues for paper.
    private static let dark = [0xffc247, 0xe8e24a, 0x9ee04a, 0x4ad07a, 0x3fd6b0, 0x3ad6ff, 0x4aa8ff, 0x7a8cff, 0xb07aff, 0xe36bd8, 0xff7ab0, 0xc8a06a]
    private static let paper = [0x8a6b00, 0x6f6a00, 0x4e7a12, 0x0b5d2a, 0x0a5f55, 0x0b5f73, 0x0b4f8a, 0x33408f, 0x5b2d8a, 0x8a2a7a, 0x9a2a55, 0x6b4f1f]

    public static func normalise(_ path: String) -> String {
        let u = path.unicodeScalars
        return u.count > 1 && u.last == "/" ? String(u.dropLast()) : path
    }

    /// FNV-1a, 32 bit, over the normalised path's UTF-8 bytes.
    public static func hash(_ path: String) -> Int64 {
        var h: UInt32 = 2166136261
        for b in normalise(path).utf8 {
            h ^= UInt32(b)
            h = h &* 16777619
        }
        return Int64(h)
    }

    /// The colour a path falls on by the formula alone.
    public static func ofPath(_ path: String) -> String { names[Int(hash(path) % Int64(names.count))] }

    /// The colour a directory carries, by name: the pin on that exact path, else the formula;
    /// nil for a pane with no directory, and where the pin says `none`. A pin that is no name
    /// of the table is no pin.
    public static func of(_ cwd: String?, pins: [String: String] = [:]) -> String? {
        guard let cwd, !cwd.isEmpty else { return nil }
        let pinned = pins[normalise(cwd)] ?? pins[cwd]
        if pinned == Colours.none { return nil }
        if let pinned, names.contains(pinned) { return pinned }
        return ofPath(cwd)
    }

    /// A name's hue as `0xRRGGBB`, for paper or for the two dark themes; nil for a word that is no name.
    public static func rgb(_ name: String?, paper: Bool) -> Int? {
        guard let name, let i = names.firstIndex(of: name) else { return nil }
        return (paper ? Colours.paper : dark)[i]
    }

    /// Whether `path` is a key the hub would keep: absolute, within the cap, no `..` segment, no control character.
    public static func validPath(_ path: String) -> Bool {
        JavaText.starts(path, "/") && path.utf8.count <= maxPathBytes
            && !path.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7f || ($0.value >= 0x80 && $0.value <= 0x9f) }
            && !JavaText.split(path, "/").contains("..")
    }
}

/// The colours the owner pinned on directories, by exact path, as the hub holds them at `rev`.
public struct ColourMap: Equatable, Hashable, Sendable {
    public var colours: [String: String]
    public var rev: Int64
    public init(colours: [String: String] = [:], rev: Int64 = 0) { self.colours = colours; self.rev = rev }
}
