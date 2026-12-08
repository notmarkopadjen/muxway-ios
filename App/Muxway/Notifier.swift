import BackgroundTasks
import MuxwayClient
import MuxwayProtocol
import UIKit
import UserNotifications

/// Local notifications for the panes that wait: one per pane, a question's answers as its
/// actions after *Open*. There is no push: the app follows its hubs while it is open and for
/// the moment iOS grants after it is left, and looks again whenever iOS wakes it for a refresh.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let model: AppModel
    private let center = UNUserNotificationCenter.current()
    /// Whether this run talks to the notification centre at all: not in a fixture or a test run,
    /// where the system's permission question would stand in front of the screen under test.
    private let live: Bool
    private var shown: [String: String] = [:]
    private var categories: [String: UNNotificationCategory] = [:]
    private var asked = false
    /// The moment after the app is left, in which the hubs are still followed (`Grace`).
    private lazy var grace = Grace(system: SystemGrace(), name: "muxway.follow") { [model] in model.stop() }

    static var refreshId: String { (Bundle.main.bundleIdentifier ?? "muxway") + ".refresh" }

    init(model: AppModel) {
        self.model = model
        let launch = Launch.read()
        self.live = launch.fixture == nil && launch.hub == nil
        super.init()
    }

    func start() {
        guard live else { return }
        center.delegate = self
    }

    /// After every listing: post what is new, take away what no longer waits.
    func listed() {
        guard live else { return }
        guard model.settings.notify, model.hasToken else {
            if !shown.isEmpty { center.removeDeliveredNotifications(withIdentifiers: Array(shown.keys)); shown = [:] }
            return
        }
        let notices = Notices.of(model.panes, withText: model.settings.notifyText)
        let plan = Notices.plan(shown: shown, now: notices)
        if !plan.remove.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: plan.remove)
            for k in plan.remove { shown[k] = nil }
        }
        center.setBadgeCount(notices.count)
        guard !plan.post.isEmpty else { return }
        Task {
            guard await allowed() else { return }
            register(plan.post)
            for n in plan.post {
                let content = UNMutableNotificationContent()
                content.title = n.title
                content.body = n.body
                content.sound = .default
                content.categoryIdentifier = Notices.category(n.choices)
                content.threadIdentifier = Keys.hub(n.key)
                // The key alone: nothing of a token, and the choices are checked again against
                // the listing before anything is sent.
                content.userInfo = ["pane": n.key]
                try? await center.add(UNNotificationRequest(identifier: n.key, content: content, trigger: nil))
                shown[n.key] = n.stamp
            }
        }
    }

    private func allowed() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined:
            if asked { return false }
            asked = true
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        default: return false
        }
    }

    /// iOS fixes a category's actions when it is registered, so each set of choices is a
    /// category of its own. *Open* is always first: a double tap on the watch, or a slip,
    /// opens and answers nothing. An answer needs the device unlocked.
    private func register(_ notices: [Notice]) {
        var changed = false
        for n in notices {
            let id = Notices.category(n.choices)
            if categories[id] != nil { continue }
            var actions = [UNNotificationAction(identifier: Notices.open, title: "Open", options: [.foreground])]
            actions += n.choices.map { UNNotificationAction(identifier: Notices.choicePrefix + $0, title: $0, options: [.authenticationRequired]) }
            categories[id] = UNNotificationCategory(identifier: id, actions: actions, intentIdentifiers: [], options: [])
            changed = true
        }
        if changed { center.setNotificationCategories(Set(categories.values)) }
    }

    // MARK: the app's phases

    func foreground() {
        grace.finish()
    }

    /// The app was left: the hubs are followed for as long as iOS grants, then nothing runs
    /// until iOS wakes the app for a refresh or the owner comes back. The grace is taken in a
    /// test run too (the UI tests leave the app and come back); the refresh only in a live one.
    func background() {
        guard model.settings.notify, model.hasToken else { grace.finish(); model.stop(); return }
        grace.begin()
        guard live else { return }
        let request = BGAppRefreshTaskRequest(identifier: Notifier.refreshId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        BGTaskScheduler.shared.submitTaskRequest(request) { _ in }
    }

    /// iOS woke the app for a refresh: one listing of every hub, and the notifications it brings.
    func refresh() async {
        await model.listAll()
        let request = BGAppRefreshTaskRequest(identifier: Notifier.refreshId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        BGTaskScheduler.shared.submitTaskRequest(request) { _ in }
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let key = notification.request.content.userInfo["pane"] as? String ?? ""
        // The pane in front needs no banner: its tile says it.
        let inFront = await MainActor.run { model.viewOpen && model.view.focused == key && model.section == .panes }
        return inFront ? [] : [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let key = response.notification.request.content.userInfo["pane"] as? String ?? ""
        let action = response.actionIdentifier
        guard Keys.valid(key) else { return }
        if action.hasPrefix(Notices.choicePrefix) {
            let choice = String(action.dropFirst(Notices.choicePrefix.count))
            let said = await model.answerFromOutside(key, choice: choice)
            if !said.hasPrefix("Answered") { await tell(said, key) }
        } else if action == Notices.open || action == UNNotificationDefaultActionIdentifier {
            await MainActor.run { _ = model.openLink("muxway://open?pane=\(key)") }
        }
    }

    /// The answer did not go: the owner is told in the same place the question was.
    private func tell(_ text: String, _ key: String) async {
        let content = UNMutableNotificationContent()
        content.title = text
        content.categoryIdentifier = Notices.plain
        content.userInfo = ["pane": key]
        try? await center.add(UNNotificationRequest(identifier: "told " + key, content: content, trigger: nil))
    }
}

/// UIKit's background task, for `Grace`. The expiration handler is called on the main thread
/// and `Grace` ends the task in it, before it returns.
@MainActor
private final class SystemGrace: GraceSystem {
    func begin(name: String, expired: @escaping () -> Void) -> Int? {
        let id = UIApplication.shared.beginBackgroundTask(withName: name) { expired() }
        return id == .invalid ? nil : id.rawValue
    }

    func end(_ id: Int) {
        UIApplication.shared.endBackgroundTask(UIBackgroundTaskIdentifier(rawValue: id))
    }
}
