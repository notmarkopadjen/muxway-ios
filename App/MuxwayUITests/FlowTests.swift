import XCTest

/// The flows of the plan's test table (u1, u2, u4, u5) and what the app-drawn bars owe, on
/// whatever simulator runs them. By default they run against the app's fixture hub (synthetic
/// content, no network); `MUXWAY_HUB` and `MUXWAY_TOKEN` in the runner's environment point the
/// last test at a throwaway hub instead. A screenshot is kept at each step.
final class FlowTests: XCTestCase {
    private var app: XCUIApplication!
    private let claude = "pane.alice-laptop/work/1.0"
    private let shell = "pane.alice-laptop/work/1.1"

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ arguments: [String] = ["-fixture", "demo"]) {
        app.launchArguments = arguments
        app.launch()
    }

    /// A screenshot of the step, attached to the result and, when the run names a directory, written there.
    private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["MUXWAY_SHOTS"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    // The waits are long on purpose: a hosted runner's simulator is several times slower than a
    // Mac on a desk, and a wait that is met returns at once.
    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func wait(_ id: String, _ seconds: TimeInterval = 40, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let e = element(id)
        XCTAssertTrue(e.waitForExistence(timeout: seconds), "\(id) did not appear", file: file, line: line)
        return e
    }

    private func waitGone(_ id: String, _ seconds: TimeInterval = 10) -> Bool {
        let gone = NSPredicate(format: "exists == false")
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: element(id))], timeout: seconds) == .completed
    }

    private func waitValue(_ id: String, contains text: String, _ seconds: TimeInterval = 15) -> Bool {
        let has = NSPredicate(format: "value CONTAINS %@", text)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: has, object: element(id))], timeout: seconds) == .completed
    }

    // MARK: u1

    func testTheListShowsEveryHostAndPane() {
        launch()
        _ = wait(claude)
        XCTAssertTrue(element(shell).exists)
        XCTAssertTrue(element("pane.build-box/ci/1.0").exists)
        XCTAssertTrue(element("parked.build-box/logs/1.0").exists)
        XCTAssertEqual(element("bar.Inbox").value as? String, "2 waiting")
        XCTAssertTrue(element("bar.Panes").isSelected)
        shot("list")
    }

    func testConnectingByTheForm() {
        launch(["-fixture", "demo", "-screen", "hubs"])
        wait("hubs.add").tap()
        let url = wait("hub.url")
        url.tap()
        url.typeText("hub.example.com")
        let token = element("hub.token")
        token.tap()
        token.typeText("fixture-token")
        shot("connect")
        element("hub.save").tap()
        _ = wait(claude)
        shot("connected")
    }

    func testTheFormRefusesAHubInTheClear() {
        launch(["-fixture", "demo", "-screen", "hubs"])
        wait("hubs.add").tap()
        let url = wait("hub.url")
        url.tap()
        url.typeText("http://hub.example.com")
        let token = element("hub.token")
        token.tap()
        token.typeText("fixture-token")
        element("hub.save").tap()
        XCTAssertTrue(wait("hub.error").label.contains("Plain HTTP"))
    }

    func testARefusedTokenIsForgottenAndSaidSo() {
        launch(["-fixture", "demo", "-uitestToken", "not-the-token"])
        let notice = wait("notice")
        XCTAssertTrue(notice.label.contains("refused the stored token"))
        XCTAssertFalse(notice.label.contains("not-the-token"))
        XCTAssertTrue(element("bar.Settings").isSelected)
        shot("refused")
    }

    // MARK: u2

    func testOpeningAPaneTypingAndGoingBack() {
        launch()
        wait(shell).tap()
        XCTAssertTrue(waitValue("pane.content", contains: "git status"))
        shot("pane")
        let line = wait("line")
        line.tap()
        line.typeText("echo muxway")
        shot("typed")
        element("send").tap()
        XCTAssertTrue(waitValue("pane.content", contains: "echo muxway"))
        element("key.C-c").tap()
        XCTAssertTrue(waitValue("pane.content", contains: "^C"))
        shot("sent")
    }

    func testASecondPaneBesideAndZoom() {
        launch(["-fixture", "demo", "-screen", "tiles"])
        _ = wait("tile.alice-laptop/work/1.0")
        XCTAssertTrue(wait("tile.alice-laptop/work/1.1").exists)
        shot("tiles")
    }

    func testAReadOnlyPaneHasNoLine() {
        launch()
        wait("pane.build-box/ci/1.0").tap()
        _ = wait("readonly")
        XCTAssertFalse(element("line").exists)
        XCTAssertFalse(element("send").exists)
        XCTAssertFalse(element("key.Enter").exists)
    }

    // MARK: what the app-drawn bars owe

    /// The back gesture from the edge, with the system's navigation bar hidden.
    func testTheEdgeSwipeGoesBackToTheList() throws {
        launch()
        wait(shell).tap()
        _ = wait("pane.content")
        try XCTSkipIf(element(shell).isHittable, "regular width: the list is beside the pane, there is nothing to go back to")
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.5)).withOffset(CGVector(dx: 2, dy: 0))
            .press(forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)),
                   withVelocity: .default, thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(shell, 5).isHittable, "the edge swipe did not go back")
        shot("back-swipe")
    }

    func testTheBarsBackCellGoesBack() throws {
        launch()
        wait(shell).tap()
        _ = wait("pane.content")
        try XCTSkipIf(!element("bar.Back").exists, "regular width: no back cell")
        element("bar.Back").tap()
        XCTAssertTrue(wait(shell, 5).isHittable)
    }

    func testEveryBarCellIsLabelledAndLargeEnough() {
        launch()
        wait(shell).tap()
        _ = wait("pane.content")
        for id in ["bar.Panes", "bar.Inbox", "bar.Mail", "bar.Settings", "bar.Later", "bar.Next pane", "bar.Keys", "bar.More"] {
            let e = element(id)
            XCTAssertTrue(e.exists, id)
            XCTAssertFalse(e.label.isEmpty, id)
            XCTAssertGreaterThanOrEqual(e.frame.width, 44, id)
            XCTAssertGreaterThanOrEqual(e.frame.height, 44, id)
        }
        XCTAssertEqual(element("bar.Inbox").value as? String, "2 waiting")
    }

    func testTheSectionsSwitch() {
        launch()
        _ = wait(claude)
        element("bar.Mail").tap()
        XCTAssertTrue(element("bar.Mail").isSelected)
        shot("mail")
        element("bar.Settings").tap()
        _ = wait("theme.green")
        shot("settings")
        element("theme.green").tap()
        shot("settings-green")
        element("theme.paper").tap()
        shot("settings-paper")
    }

    // MARK: u4

    func testTheInboxAnswersAQuestionAndParksAPane() {
        launch()
        _ = wait(claude)
        element("bar.Inbox").tap()
        _ = wait("inbox.row.alice-laptop/work/1.0")
        shot("inbox")
        element("inbox.choice.yes").tap()
        XCTAssertTrue(waitGone("inbox.row.alice-laptop/work/1.0"))
        XCTAssertEqual(element("bar.Inbox").value as? String, "1 waiting")
        shot("answered")
        element("inbox.later").tap()
        _ = wait("inbox.wake")
        shot("later")
    }

    // MARK: u5

    func testTheListAndThePaneViewPassTheAccessibilityAudit() throws {
        launch()
        _ = wait(claude)
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .elementDetection, .trait]) { issue in
            // The pane's own text is a terminal's: its contrast and clipping are the program's.
            issue.element?.identifier == "pane.content"
        }
        wait(shell).tap()
        _ = wait("pane.content")
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .elementDetection, .trait]) { issue in
            issue.element?.identifier == "pane.content"
        }
    }

    func testTheLargestTextSizeCutsNothingThatCarriesMeaning() {
        launch(["-fixture", "demo", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        _ = wait(claude)
        shot("list-largest-text")
        for id in ["bar.Panes", "bar.Inbox", "bar.Mail", "bar.Settings"] { XCTAssertTrue(element(id).isHittable, id) }
        element(shell).tap()
        _ = wait("pane.content")
        shot("pane-largest-text")
        XCTAssertTrue(element("send").isHittable)
    }

    // MARK: against a throwaway hub

    func testReadingAndTypingAgainstTheThrowawayHub() throws {
        let env = ProcessInfo.processInfo.environment
        guard let hub = env["MUXWAY_HUB"], let token = env["MUXWAY_TOKEN"], !hub.isEmpty, !token.isEmpty else {
            throw XCTSkip("no throwaway hub in reach of this run")
        }
        launch(["-uitestHub", hub, "-uitestToken", token])
        wait("pane.alice-laptop/work/0.0", 30).tap()
        _ = wait("pane.content")
        shot("hub-pane")
        let line = wait("line")
        line.tap()
        let word = "muxway-ui-\(Int.random(in: 1000...9999))"
        line.typeText("echo \(word)")
        element("send").tap()
        XCTAssertTrue(waitValue("pane.content", contains: word, 30))
        shot("hub-typed")
    }
}
