import Foundation
import MuxwayProtocol

/// The microphone on the line: a clip the owner recorded goes to the hub's transcriber, and the
/// words it heard land on the input line, unsent. No client talks to a speech service itself.
extension AppModel {
    /// Whether the microphone stands in the deck for the pane: one this client may write, on a
    /// hub that has a transcriber (asked once per sign-in, `Conn.probed`).
    public func hears(_ key: String) -> Bool { pane(key)?.writable == true && conn(of: key)?.transcriber == true }

    /// A recorded clip, as `Clip.wav` makes it, to the hub of the pane; its words onto the line
    /// after a space, for the owner to read and send. A writer's call, half a second at least,
    /// one clip every five seconds. The clip is held only for the request and never stored;
    /// the text is cleaned of control characters as typed text is. Nothing reaches the pane.
    @discardableResult
    public func hear(_ key: String, wav: Data) async -> Bool {
        guard hears(key), let c = conn(of: key), !hearing else { return false }
        guard Clip.longEnough(wav) else { sendError = Clip.tooShort; return false }
        let (since, over) = nowMs.subtractingReportingOverflow(lastClipAt)
        guard over || since >= Clip.everyMs else { sendError = Clip.tooFast; return false }
        lastClipAt = nowMs
        hearing = true
        defer { hearing = false }
        used()
        do {
            let words = try await c.api.transcribe(wav).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { sendError = Clip.tooShort; return false }
            line = Clip.onLine(line, words: words)
            return true
        } catch let e as ApiError {
            if e.code == "unauthorized" { tokenRefused(c); sendError = e.message } else
            if e.code == "read_only" || e.code == "forbidden" { sendError = e.message } else { sendError = Clip.refusal(e.code) }
        } catch {
            sendError = Clip.unavailable
        }
        return false
    }
}
