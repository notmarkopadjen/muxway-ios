import AVFoundation
import MuxwayProtocol
import SwiftUI

/// The microphone, for one clip at a time: 16 kHz mono 16-bit PCM gathered in memory (`Clip`),
/// sixty seconds at most. The system's permission is asked at the first clip, never at launch;
/// the audio session is active only while a clip records, so the system's recording indicator
/// is honest; nothing is written to disk and nothing is logged. What becomes of the clip is the
/// model's (`AppModel.hear`): to the owner's hub alone.
@MainActor
final class Recorder: ObservableObject {
    @Published private(set) var recording = false
    /// The meter and the whole seconds, for the line's place.
    @Published private(set) var status = ""
    /// Run when a clip ends by itself, full at sixty seconds.
    var onFull: () -> Void = {}

    private var clip = Clip()
    private var engine: AVAudioEngine?
    private var stub: Timer?
    /// One more with every start and every end: a frame that arrives late belongs to no clip.
    private var turn = 0

    /// Starts a clip. Returns why not, in every client's words, or nil when it records.
    func start() async -> String? {
        guard !recording else { return nil }
        turn += 1
        let mine = turn
        clip = Clip()
        if Stubs.clip { return startStub() }
        guard await AVAudioApplication.requestRecordPermission() else { return Clip.refused }
        // The owner let go, or left the pane, while the system asked.
        guard mine == turn, !recording else { return nil }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
        } catch {
            return Clip.noMicrophone
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let from = input.outputFormat(forBus: 0)
        guard from.sampleRate > 0, from.channelCount > 0,
              let to = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(Clip.sampleRate), channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: from, to: to) else {
            close()
            return Clip.noMicrophone
        }
        input.installTap(onBus: 0, bufferSize: 4096, format: from) { [weak self] buffer, _ in
            // On the audio thread: resampled here, handed to the main actor as bytes.
            guard let frame = Recorder.convert(buffer, converter, to) else { return }
            DispatchQueue.main.async { self?.took(frame, mine) }
        }
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            close()
            return Clip.noMicrophone
        }
        self.engine = engine
        recording = true
        status = Clip.status([], seconds: 0)
        return nil
    }

    /// Ends the clip and closes the microphone at once. The WAV, for the hub.
    func stop() -> Data {
        end()
        let wav = clip.wav()
        clip = Clip()
        return wav
    }

    /// Ends the clip and forgets it.
    func drop() {
        end()
        clip = Clip()
    }

    private func end() {
        turn += 1
        stub?.invalidate()
        stub = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            self.engine = nil
            close()
        }
        if recording { recording = false }
        status = ""
    }

    private func close() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func took(_ frame: Data, _ of: Int) {
        guard recording, of == turn else { return }
        clip.push(frame)
        status = Clip.status(clip.levels, seconds: clip.seconds)
        if clip.full { onFull() }
    }

    /// One buffer of the microphone's own format as 16 kHz mono 16-bit samples.
    nonisolated private static func convert(_ buffer: AVAudioPCMBuffer, _ converter: AVAudioConverter, _ to: AVAudioFormat) -> Data? {
        let ratio = to.sampleRate / buffer.format.sampleRate
        guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32) else { return nil }
        var given = false
        var failure: NSError?
        let status = converter.convert(to: out, error: &failure) { _, state in
            if given {
                state.pointee = .noDataNow
                return nil
            }
            given = true
            state.pointee = .haveData
            return buffer
        }
        guard status != .error, out.frameLength > 0, let samples = out.int16ChannelData else { return nil }
        return Data(bytes: samples[0], count: Int(out.frameLength) * 2)
    }

    /// For the UI tests (`-uitestClip YES`, a debug build): a simulator has no microphone to
    /// speak into, so the clip is a made-up tone, a tenth of a second ten times a second.
    private func startStub() -> String? {
        let mine = turn
        recording = true
        status = Clip.status([], seconds: 0)
        var frame = Data(capacity: Clip.sampleRate / 5)
        for i in 0..<Clip.sampleRate / 10 {
            let s = Int16(6000 * sin(Double(i) * 2 * .pi * 440 / Double(Clip.sampleRate)))
            frame.append(UInt8(truncatingIfNeeded: s))
            frame.append(UInt8(truncatingIfNeeded: s >> 8))
        }
        stub = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.took(frame, mine) }
        }
        return nil
    }
}

/// What a UI test puts in place of a thing no test can drive. A debug build only.
enum Stubs {
    /// `-uitestClip YES`: the microphone is a made-up tone.
    static let clip: Bool = flag("uitestClip")
    /// `-uitestPhoto YES`: *Send a photo or video* sends a made-up picture; the system's picker
    /// runs out of process and a hosted runner cannot drive it.
    static let photo: Bool = flag("uitestPhoto")

    private static func flag(_ name: String) -> Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: name)
        #else
        return false
        #endif
    }
}
