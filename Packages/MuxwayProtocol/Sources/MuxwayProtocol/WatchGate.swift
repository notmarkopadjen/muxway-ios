import Foundation

/// The phone's side of `Wire`: every request from the watch passes here before a hub sees
/// anything. The address is a key that must be in the current listing, and goes to its hub, a write needs the pane writable,
/// the owner's permission and room under the rate limit, and a text is cleaned as the phone
/// cleans its own; a heard clip is typed once, by its id; a question's answer must be one of
/// the choices the listing carries for that pane. A text, and only a text, may ask for a brief
/// answer. Nothing here logs.
///
/// Not thread-safe: a gate belongs to one actor (the app's main actor, say), and every call is
/// made from it. A call runs on the caller's actor (`isolation`, which callers leave alone), so
/// the closures the gate was given are called there too. The calls to a hub suspend; requests
/// that arrive meanwhile wait their turn, so a gate handles one at a time and in order, and a
/// request the watch repeats while its first copy is on its way is written once.
public final class WatchGate {
    public static let perMinute = 10
    public static let refused = "refused"
    /// The owner has not switched *watch may answer* on.
    public static let notAllowed = "not_allowed"
    /// The clip did not arrive whole.
    public static let noClip = "no_clip"
    public static let readOnly = "read_only"
    /// The question was answered or ended before this answer arrived.
    public static let noQuestion = "no_question"
    public static let tooShort = "too_short"
    public static let rateLimited = "rate_limited"
    public static let noTranscriber = "no_transcriber"
    public static let noConnection = "no_connection"
    public static let paused = "paused"

    private let apiFor: (String) -> Api?
    private let panes: () -> [Pane]
    private let allowed: () -> Bool
    private let clock: () -> Int64
    private let brief: (Pane) -> Bool

    /// The answers already given, by request id, oldest first.
    private var done: [String: Wire.Done] = [:]
    private var doneOrder: [String] = []
    /// The texts heard and not yet typed, by clip id, oldest first.
    private var heard: [String: String] = [:]
    private var heardOrder: [String] = []
    private var writes: [Int64] = []
    private var transcriber: [String: Bool] = [:]
    /// The hub of the pane the watch read last; its transcriber hears the next clip.
    private var lastHub = ""
    /// Whether a request is being handled, and the ones waiting for it to end, first come first.
    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    /// `apiFor`: the client of the hub with that id, when there is one. `clock`: milliseconds.
    /// `brief`: whether a text for the pane goes with the wish for a brief answer: the owner's
    /// setting, on a host that lists `brief`. The gate adds that the pane runs Claude Code.
    public init(apiFor: @escaping (String) -> Api?, panes: @escaping () -> [Pane], allowed: @escaping () -> Bool,
                clock: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) },
                brief: @escaping (Pane) -> Bool = { _ in false }) {
        self.apiFor = apiFor
        self.panes = panes
        self.allowed = allowed
        self.clock = clock
        self.brief = brief
    }

    /// A `Wire.Request.read`: the pane's tail, or no lines when it has not changed since `etag`.
    public func read(_ id: String, address: String, etag: String, isolation: isolated (any Actor)? = #isolation) async -> Wire.Tail {
        await enter(isolation)
        defer { leave() }
        guard let pane = panes().first(where: { $0.key == address }), let api = apiFor(pane.hub) else {
            return Wire.Tail(id: id, address: address, etag: "", lines: nil, writable: false, transcriber: false, error: WatchGate.refused)
        }
        lastHub = pane.hub
        do {
            let got = try await api.read(pane.address, lines: Wire.tailLines, etag: etag.isEmpty ? nil : etag)
            let lines = got.map { Wire.lines($0.content) }
            var hears = false
            if pane.writable { hears = await hasTranscriber(pane.hub, api, isolation) }
            return Wire.Tail(id: id, address: address, etag: got?.etag ?? etag, lines: lines, writable: pane.writable,
                             transcriber: hears, error: "", command: pane.command)
        } catch {
            return Wire.Tail(id: id, address: address, etag: "", lines: nil, writable: pane.writable, transcriber: false,
                             error: reason(error), command: pane.command)
        }
    }

    /// A `Wire.Request.key`: one of `Wire.keys`, and no other.
    public func key(_ id: String, address: String, key: String, isolation: isolated (any Actor)? = #isolation) async -> Wire.Done {
        await write(id, address, Wire.keys.contains(key) ? key : nil, isolation) { api, address, k in
            try await api.key(address, name: k)
        }
    }

    /// A `Wire.Request.answer`: a choice the listing carries for that pane.
    public func answer(_ id: String, address: String, choice: String, isolation: isolated (any Actor)? = #isolation) async -> Wire.Done {
        let offered = panes().first { $0.key == address }?.attention?.choices ?? []
        return await write(id, address, offered.contains(choice) ? choice : nil, isolation) { api, address, c in
            try await api.answer(address, choice: c)
        }
    }

    /// Parks the pane or wakes it: a write, under the same gate as an answer.
    public func later(_ id: String, address: String, on: Bool, isolation: isolated (any Actor)? = #isolation) async -> Wire.Done {
        await write(id, address, on ? "on" : "off", isolation) { api, address, v in
            try await api.later(address, on: v == "on")
        }
    }

    /// A `Wire.Request.text`: `text` as typed, or the text heard of the clip `heard` names.
    public func text(_ id: String, address: String, text: String, heard clip: String, enter: Bool,
                     isolation: isolated (any Actor)? = #isolation) async -> Wire.Done {
        // The watch is a small screen: its prompt asks for a short answer, where the pane runs
        // Claude Code and its host takes the word. The Enter after it is a key and carries nothing.
        let pane = panes().first { $0.key == address }
        var short = false
        if let pane, Lens.isClaude(pane) { short = brief(pane) }
        let fresh = short
        return await write(id, address, nil, isolation, what: { [self] in
            // Read when the request's turn has come: a clip is typed once, also when the watch asks twice.
            if !clip.isEmpty { return heard[clip] }
            let typed = Input.typed(text)
            return !typed.isEmpty && Input.utf8Length(typed) <= Input.maxTextBytes ? typed : nil
        }, send: { [self] api, address, t in
            try await api.type(address, text: t, brief: fresh)
            forget(clip)
            if enter { try await api.key(address, name: "Enter") }
        })
    }

    /// A clip to the hub's transcriber; the text is kept under `id` for one text request that names it.
    public func transcribe(_ id: String, wav: Data, isolation: isolated (any Actor)? = #isolation) async -> Wire.Heard {
        await enter(isolation)
        defer { leave() }
        if !allowed() { return Wire.Heard(id: id, text: "", error: WatchGate.notAllowed) }
        if wav.count > Wire.maxClipBytes { return Wire.Heard(id: id, text: "", error: WatchGate.refused) }
        if wav.count < 44 + Clip.sampleRate { return Wire.Heard(id: id, text: "", error: WatchGate.tooShort) }
        guard let api = apiFor(lastHub) else { return Wire.Heard(id: id, text: "", error: WatchGate.noTranscriber) }
        do {
            let text = try await api.transcribe(wav)
            if text.isEmpty { return Wire.Heard(id: id, text: "", error: WatchGate.tooShort) }
            if heard[id] == nil { heardOrder.append(id) }
            heard[id] = text
            while heardOrder.count > 8 { heard[heardOrder.removeFirst()] = nil }
            return Wire.Heard(id: id, text: text)
        } catch {
            return Wire.Heard(id: id, text: "", error: clipReason(error))
        }
    }

    private func forget(_ clip: String) {
        if heard.removeValue(forKey: clip) != nil { heardOrder.removeAll { $0 == clip } }
    }

    /// `fixed`, or what `what` gives, is nil when the request itself is not one the watch may make.
    private func write(_ id: String, _ address: String, _ fixed: String?, _ isolation: isolated (any Actor)?,
                       what: (() -> String?)? = nil, send: (Api, String, String) async throws -> Void) async -> Wire.Done {
        await enter(isolation)
        defer { leave() }
        if let before = done[id] { return before }
        let what = what.map { $0() } ?? fixed
        let pane = panes().first { $0.key == address }
        let api = pane.flatMap { apiFor($0.hub) }
        let answer: Wire.Done
        if let what, let pane, let api {
            if !allowed() {
                answer = Wire.Done(id: id, ok: false, error: WatchGate.notAllowed)
            } else if !pane.writable {
                answer = Wire.Done(id: id, ok: false, error: WatchGate.readOnly)
            } else if !underLimit() {
                answer = Wire.Done(id: id, ok: false, error: WatchGate.refused)
            } else {
                do {
                    try await send(api, pane.address, what)
                    answer = Wire.Done(id: id, ok: true)
                } catch {
                    answer = Wire.Done(id: id, ok: false, error: reason(error))
                }
            }
        } else {
            answer = Wire.Done(id: id, ok: false, error: WatchGate.refused)
        }
        done[id] = answer
        doneOrder.append(id)
        while doneOrder.count > 64 { done[doneOrder.removeFirst()] = nil }
        return answer
    }

    /// One write a second, ten a minute.
    private func underLimit() -> Bool {
        let now = clock()
        while let first = writes.first, now - first >= 60_000 { writes.removeFirst() }
        if writes.count >= WatchGate.perMinute { return false }
        if let last = writes.last, now - last < 1_000 { return false }
        writes.append(now)
        return true
    }

    private func hasTranscriber(_ hub: String, _ api: Api, _ isolation: isolated (any Actor)?) async -> Bool {
        if let known = transcriber[hub] { return known }
        guard let has = try? await api.hasTranscriber() else { return false }
        transcriber[hub] = has
        return has
    }

    /// The short reason the watch is told; never the hub's own text. What is no answer of a hub's
    /// at all (an argument the client itself refused) is refused.
    private func reason(_ error: Error) -> String {
        guard let e = error as? ApiError else { return WatchGate.refused }
        switch e.code {
        case "read_only", "forbidden": return WatchGate.readOnly
        case "bad_input", "not_found": return WatchGate.refused
        case "no_question": return WatchGate.noQuestion
        case "rate_limited": return WatchGate.rateLimited
        default: return WatchGate.noConnection
        }
    }

    private func clipReason(_ error: Error) -> String {
        guard let e = error as? ApiError else { return WatchGate.refused }
        switch e.code {
        case "read_only", "forbidden": return WatchGate.readOnly
        case "bad_input": return WatchGate.tooShort
        case "too_large": return WatchGate.refused
        case "rate_limited": return WatchGate.rateLimited
        case "not_found", "provider_unavailable": return WatchGate.noTranscriber
        default: return WatchGate.noConnection
        }
    }

    /// Waits until no other request is being handled, then takes the turn.
    private func enter(_ isolation: isolated (any Actor)?) async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Gives the turn to the request that waited longest, if one does.
    private func leave() {
        if waiting.isEmpty {
            busy = false
        } else {
            waiting.removeFirst().resume()
        }
    }
}
