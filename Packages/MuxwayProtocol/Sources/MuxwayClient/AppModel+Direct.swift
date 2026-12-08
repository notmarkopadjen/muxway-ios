import Foundation
import MuxwayProtocol

/// One press typed straight into a pane: text as the keyboard gave it, or a named key.
public enum Typed: Equatable, Sendable {
    case text(String)
    case key(String)
}

extension AppModel {
    /// The most presses waiting to leave for one pane; past that a press is refused, not kept.
    public static let maxQueued = 256

    /// Direct typing: a press of the on-screen keyboard while the pane's cursor has it. The
    /// model sends one request per pane at a time, so presses wait in a queue and leave in
    /// order, the text pressed while a request was out together in the next one. Text is
    /// cleaned as the line's is (no control character leaves), Return and Tab are the named
    /// keys, and a key must be one of the grammar's. Nothing is queued for a pane this token
    /// cannot write.
    @discardableResult
    public func direct(_ key: String, _ typed: Typed) -> Bool {
        guard pane(key)?.writable == true else { return false }
        switch typed {
        case .text(let s):
            if s == "\n" || s == "\r" || s == "\r\n" { return direct(key, .key("Enter")) }
            if s == "\t" { return direct(key, .key("Tab")) }
            guard !Input.typed(s).isEmpty else { return false }
            guard Input.utf8Length(Input.typed(s)) <= Input.maxTextBytes else { sendError = ApiError.messageFor(0, "too_large"); return false }
        case .key(let name):
            guard Input.isKey(name), (host(of: key)?.keys ?? 0) >= 2 || Input.oldKeys.contains(name) else { return false }
        }
        let v = state(key)
        guard v.queued.count < AppModel.maxQueued else {
            sendError = "Typed faster than the hub takes it"
            return false
        }
        v.queued.append(typed)
        flushTyped(key)
        return true
    }

    /// How many presses wait for a pane.
    public func queuedCount(_ key: String) -> Int { state(key).queued.count }

    /// The next of the queue, when nothing is out for the pane: a key alone, or the text at the
    /// queue's head together, up to the cap of one request. A send refused drops the queue: what
    /// follows a lost press would land somewhere it was not meant to.
    func flushTyped(_ key: String) {
        let v = state(key)
        guard !v.busy, let first = v.queued.first else { return }
        let sent: Bool
        if case .key(let name) = first {
            v.queued.removeFirst()
            sent = self.key(key, name: name)
        } else {
            var text = ""
            while case .text(let t)? = v.queued.first, Input.utf8Length(Input.typed(text + t)) <= Input.maxTextBytes {
                text += t
                v.queued.removeFirst()
            }
            sent = type(key, text: text, enter: false)
        }
        if !sent { v.queued.removeAll() }
    }

    /// A file for the pane's program: into its host's inbox, and the path the host gave it onto
    /// the input line, for the owner to send. A writer's call; at most `Files.maxBytes`; of the
    /// device's name only the extension leaves (`Api.sendFile`).
    @discardableResult
    public func sendFile(_ key: String, data: Data, name: String?, mime: String?) async -> Bool {
        guard pane(key)?.writable == true, let c = conn(of: key) else { return false }
        guard data.count > 0, Files.fits(Int64(data.count)) else {
            sendError = "A file goes up to \(Files.size(Int64(Files.maxBytes)))"
            return false
        }
        let shown = Input.printable(name ?? "file")
        fileGoing = "⇪ \(String(shown.prefix(Files.maxName))) · \(Files.size(Int64(data.count)))…"
        defer { fileGoing = nil }
        used()
        do {
            let sent = try await c.api.sendFile(state(key).address, data: data, type: Files.type(mime, name: name), ext: Files.ext(name))
            let gap = line.isEmpty || line.hasSuffix(" ") ? "" : " "
            line += gap + Input.typed(sent.path) + " "
            return true
        } catch let e as ApiError {
            sendError = e.message
            if e.code == "unauthorized" { tokenRefused(c) }
        } catch {
            sendError = "The file did not go"
        }
        return false
    }
}
