import Foundation
import MuxwayProtocol

// The watch: the board it is sent, and its requests through the gate.
extension AppModel {
    /// The board for the wrist: every pane ranked, with the pane's text only when the owner
    /// lets notifications carry it.
    public func boardJson() -> String {
        Board.rank(panes, at: nowSeconds, withText: settings.notifyText, status: { self.status($0) }).json()
    }

    /// The watch asked while the app may be asleep: a listing no older than ten seconds.
    public func listForWatch() async {
        let newest = conns.map(\.lastListAt).min() ?? 0
        if nowMs - newest > 10_000 { await listAll() }
    }

    private func theGate() -> WatchGate {
        if let gate { return gate }
        let made = WatchGate(
            apiFor: { [weak self] hub in self?.conn(hub)?.api },
            panes: { [weak self] in self?.panes ?? [] },
            allowed: { [weak self] in self?.settings.watchAnswer ?? false },
            clock: { [weak self] in self?.nowMs ?? 0 },
            brief: { [weak self] pane in
                guard let self, self.settings.watchBrief else { return false }
                return self.hosts.first { $0.hub == pane.hub && $0.name == pane.host }?.brief == true
            })
        gate = made
        return made
    }

    /// One request of the watch, answered: the path and the body of what goes back, or nil for
    /// something that is not a request. Nothing is sent to a hub that the gate did not pass.
    public func watch(_ path: String, body: Data) async -> (path: String, body: Data)? {
        guard let request = Wire.request(path, bytes: body) else { return nil }
        await listForWatch()
        let gate = theGate()
        switch request {
        case let .read(id, address, etag):
            return (Wire.tail, Wire.tail(await gate.read(id, address: address, etag: etag)))
        case let .key(id, address, key):
            let done = await gate.key(id, address: address, key: key)
            if done.ok { refreshList() }
            return (Wire.done, Wire.done(done))
        case let .text(id, address, text, heard, enter):
            return (Wire.done, Wire.done(await gate.text(id, address: address, text: text, heard: heard, enter: enter)))
        case let .answer(id, address, choice):
            let done = await gate.answer(id, address: address, choice: choice)
            if done.ok { await listAll() }
            return (Wire.done, Wire.done(done))
        case let .later(id, address, on):
            let done = await gate.later(id, address: address, on: on)
            if done.ok { await listAll() }
            return (Wire.done, Wire.done(done))
        }
    }
}
