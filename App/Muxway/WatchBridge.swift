import Foundation
import MuxwayClient
import MuxwayProtocol
import WatchConnectivity

/// The phone's end of the watch link. The watch holds no token: it asks, and every request
/// passes the model's gate (`WatchGate`) before a hub sees anything. A message from the watch
/// wakes this app in the background; it lists, answers and goes back to sleep.
@MainActor
final class WatchBridge: NSObject, WCSessionDelegate {
    private let model: AppModel
    private var session: WCSession? { WCSession.isSupported() ? WCSession.default : nil }
    private var sent = ""

    init(model: AppModel) {
        self.model = model
        super.init()
    }

    func start() {
        guard let session else { return }
        session.delegate = self
        session.activate()
    }

    /// After every listing the board goes to the watch as the application context, which the
    /// system delivers when it can: the watch and its complications have it without asking.
    func listed() {
        guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let json = model.boardJson()
        let stamp = json + model.settings.theme
        // The board carries its own time: only what the rows say is compared.
        guard stamp != sent else { return }
        sent = stamp
        try? session.updateApplicationContext(["board": json, "theme": model.settings.theme])
    }

    private func reply(_ message: [String: Any]) async -> [String: Any] {
        guard let path = message["path"] as? String, path.utf8.count <= 64 else { return [:] }
        switch path {
        case "/board":
            await model.listForWatch()
            return ["board": model.boardJson(), "theme": model.settings.theme]
        case "/open":
            guard let key = message["address"] as? String, Keys.valid(key) else { return [:] }
            _ = model.openLink("muxway://open?pane=\(key)")
            return ["ok": true]
        default:
            guard let body = message["body"] as? Data, body.count <= Wire.maxBytes,
                  let answer = await model.watch(path, body: body) else { return [:] }
            return ["path": answer.path, "body": answer.body]
        }
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.listed() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        // Only property-list values cross the link; they are copied out before the hop.
        let path = message["path"] as? String
        let body = message["body"] as? Data
        let address = message["address"] as? String
        Task { @MainActor in
            var copy: [String: Any] = [:]
            if let path { copy["path"] = path }
            if let body { copy["body"] = body }
            if let address { copy["address"] = address }
            replyHandler(await self.reply(copy))
        }
    }
}
