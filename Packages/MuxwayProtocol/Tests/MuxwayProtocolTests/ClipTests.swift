import XCTest
@testable import MuxwayProtocol

final class ClipTests: XCTestCase {
    private func u16(_ b: Data, _ at: Int) -> UInt16 { UInt16(b[b.startIndex + at]) | (UInt16(b[b.startIndex + at + 1]) << 8) }
    private func int(_ b: Data, _ at: Int) -> Int { Int(Int32(bitPattern: UInt32(u16(b, at)) | (UInt32(u16(b, at + 2)) << 16))) }
    private func short(_ b: Data, _ at: Int) -> Int { Int(Int16(bitPattern: u16(b, at))) }
    private func ascii(_ b: Data, _ at: Int, _ n: Int) -> String { String(decoding: b[(b.startIndex + at)..<(b.startIndex + at + n)], as: UTF8.self) }
    private func frame(_ ms: Int, _ value: Int) -> Data {
        var out = Data(count: Clip.sampleRate * 2 * ms / 1000)
        for i in 0..<(out.count / 2) { out[i * 2] = UInt8(truncatingIfNeeded: value); out[i * 2 + 1] = UInt8(truncatingIfNeeded: value >> 8) }
        return out
    }

    func testWavHeaderIsWhatTheHubChecks() {
        let pcm = Data([0, 0, 232, 3, 24, 252, 255, 127])
        let b = Clip.wav(pcm)
        XCTAssertEqual(44 + 8, b.count)
        XCTAssertEqual("RIFF", ascii(b, 0, 4))
        XCTAssertEqual(36 + 8, int(b, 4))
        XCTAssertEqual("WAVE", ascii(b, 8, 4))
        XCTAssertEqual("fmt ", ascii(b, 12, 4))
        XCTAssertEqual(16, int(b, 16))
        XCTAssertEqual(1, short(b, 20))
        XCTAssertEqual(1, short(b, 22))
        XCTAssertEqual(16000, int(b, 24))
        XCTAssertEqual(32000, int(b, 28))
        XCTAssertEqual(2, short(b, 32))
        XCTAssertEqual(16, short(b, 34))
        XCTAssertEqual("data", ascii(b, 36, 4))
        XCTAssertEqual(8, int(b, 40))
        XCTAssertEqual(1000, short(b, 46))
        XCTAssertEqual(-1000, short(b, 48))
        XCTAssertEqual(32767, short(b, 50))
    }

    func testStopsAtSixtySecondsAndKnowsWhenItIsTooShort() {
        let c = Clip()
        XCTAssertFalse(c.sendable)
        c.push(frame(400, 0))
        XCTAssertFalse(c.sendable)
        c.push(frame(100, 0))
        XCTAssertTrue(c.sendable)
        XCTAssertEqual(0.5, c.seconds, accuracy: 1e-9)
        let second = frame(1000, 100)
        for _ in 0..<70 { c.push(second) }
        XCTAssertTrue(c.full)
        XCTAssertEqual(Clip.maxBytes, c.bytes)
        XCTAssertEqual(60.0, c.seconds, accuracy: 1e-9)
        XCTAssertEqual(0, c.push(second))
        XCTAssertEqual(44 + Clip.maxBytes, c.wav().count)
    }

    func testLoudnessAndMeter() {
        XCTAssertEqual(0, Clip.rms(frame(100, 0)))
        XCTAssertEqual(1, Clip.rms(frame(100, 16000)))
        XCTAssertEqual(0.25, Clip.rms(frame(100, 2000)), accuracy: 1e-6)
        XCTAssertEqual(0, Clip.rms(Data()))
        XCTAssertEqual("▁▁▁▁▁▁▁▁", Clip.meter([]))
        XCTAssertEqual("▁▁▁▁▁▁▅█", Clip.meter([0, 0.5, 1]))
        XCTAssertEqual("▁▁▅", Clip.meter([0.5], width: 3))
        let c = Clip()
        for _ in 0..<10 { c.push(frame(100, 2000)) }
        XCTAssertEqual(8, c.levels.count)
        XCTAssertEqual("▃▃▃▃▃▃▃▃", Clip.meter(c.levels))
    }
}
