import Foundation

/// A spoken clip: 16 kHz mono 16-bit PCM gathered in memory up to sixty seconds, wrapped in
/// the WAV the hub takes, and dropped after. Nothing is stored.
public final class Clip {
    public static let sampleRate = 16_000
    public static let maxSeconds = 60
    public static let minSeconds = 0.5
    public static let maxBytes = sampleRate * 2 * maxSeconds
    /// Frames the meter shows: the last eight.
    public static let meterWidth = 8
    private static let blocks: [Character] = Array("▁▂▃▄▅▆▇█")

    /// Loudness of a frame of 16-bit samples, 0 to 1; `n` bytes of it, all when nil.
    public static func rms(_ buf: Data, n: Int? = nil) -> Double {
        let samples = min(max(n ?? buf.count, 0), buf.count) / 2
        if samples == 0 { return 0 }
        var sum = 0.0
        let base = buf.startIndex
        for i in 0..<samples {
            let s = Double(Int16(bitPattern: UInt16(buf[base + i * 2]) | (UInt16(buf[base + i * 2 + 1]) << 8)))
            sum += s * s
        }
        return min(1.0, (sum / Double(samples)).squareRoot() / 8000)
    }

    /// The last levels as block characters, oldest left, padded to the width.
    public static func meter(_ levels: [Double], width: Int = meterWidth) -> String {
        let last = levels.suffix(max(width, 0))
        var out = String(repeating: blocks[0], count: max(width - last.count, 0))
        for l in last {
            let at = l.isNaN ? 0 : Int(min(max(l * Double(blocks.count), 0), Double(blocks.count)))
            out.append(blocks[min(blocks.count - 1, at)])
        }
        return out
    }

    /// A 44-byte RIFF/WAVE header around mono 16-bit PCM.
    public static func wav(_ pcm: Data, sampleRate: Int = sampleRate) -> Data {
        var out = Data(capacity: 44 + pcm.count)
        func ascii(_ s: String) { out.append(contentsOf: Array(s.utf8)) }
        func u32(_ v: Int) { for i in 0..<4 { out.append(UInt8(truncatingIfNeeded: v >> (8 * i))) } }
        func u16(_ v: Int) { out.append(UInt8(truncatingIfNeeded: v)); out.append(UInt8(truncatingIfNeeded: v >> 8)) }
        ascii("RIFF"); u32(36 + pcm.count); ascii("WAVE")
        ascii("fmt "); u32(16); u16(1); u16(1)
        u32(sampleRate); u32(sampleRate &* 2); u16(2); u16(16)
        ascii("data"); u32(pcm.count)
        out.append(pcm)
        return out
    }

    /// The refusals, in every client's words (the core's `docs/ui-guideline.md`, *Microphone*).
    public static let refused = "microphone refused"
    public static let noMicrophone = "no microphone"
    public static let tooShort = "too short"
    public static let tooFast = "one clip every five seconds"
    public static let unavailable = "transcriber unavailable"

    /// The hub takes one clip per five seconds from a principal; the client asks no sooner.
    public static let everyMs: Int64 = 5_000

    /// Whether a WAV as `wav()` makes it holds the half second the hub asks for.
    public static func longEnough(_ wav: Data) -> Bool { Double(wav.count - 44) >= minSeconds * Double(sampleRate) * 2 }

    /// What the hub's refusal of a clip is called.
    public static func refusal(_ code: String) -> String {
        switch code {
        case "bad_input": return tooShort
        case "rate_limited": return tooFast
        default: return unavailable
        }
    }

    /// The heard words on the line: after a space when something is typed there, never sent.
    public static func onLine(_ line: String, words: String) -> String {
        let last = line.unicodeScalars.last
        return line + (last == nil || last == " " || last == "\n" ? "" : " ") + words
    }

    /// What stands in the line's place while a clip records: the meter and the whole seconds.
    public static func status(_ levels: [Double], seconds: Double) -> String { "● \(meter(levels)) \(Int(seconds)) s" }

    private var pcm = Data()
    private var recent: [Double] = []

    public init() {}

    /// Loudness of the last frames, oldest first.
    public var levels: [Double] { recent }

    public var bytes: Int { pcm.count }
    public var seconds: Double { Double(bytes) / (Double(Clip.sampleRate) * 2.0) }
    public var full: Bool { bytes >= Clip.maxBytes }
    public var sendable: Bool { seconds >= Clip.minSeconds }

    /// One frame from the microphone; what does not fit in sixty seconds is dropped. Returns its loudness.
    @discardableResult
    public func push(_ buf: Data, n: Int? = nil) -> Double {
        let take = min(min(n ?? buf.count, buf.count), Clip.maxBytes - bytes)
        if take <= 0 { return 0 }
        let frame = buf.prefix(take)
        pcm.append(frame)
        let level = Clip.rms(frame)
        recent.append(level)
        if recent.count > Clip.meterWidth { recent.removeFirst(recent.count - Clip.meterWidth) }
        return level
    }

    public func wav() -> Data { Clip.wav(pcm) }
}
