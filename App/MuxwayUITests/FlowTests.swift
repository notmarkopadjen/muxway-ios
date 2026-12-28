import XCTest

/// The flows of the plan's test table (u1, u2, u4, u5) and what the app-drawn bars owe, on
/// whatever simulator runs them. By default they run against the app's fixture hub (synthetic
/// content, no network); `MUXWAY_HUB` and `MUXWAY_TOKEN` in the runner's environment point the
/// last test at a throwaway hub instead. A screenshot is kept at each step.
final class FlowTests: XCTestCase {
    private var app: XCUIApplication!
    private let claude = "pane.alice-laptop/work/1.0"
    private let shell = "pane.alice-laptop/work/1.1"

    /// Which configuration the run script says this is: `duo-open` and `duo-half` set the pose
    /// themselves, before every test, and check after every launch that the inner display took the app.
    private var config: String { ProcessInfo.processInfo.environment["MUXWAY_CONFIG"] ?? "" }
    private var open: Bool { config == "duo-open" }
    private var half: Bool { config == "duo-half" }
    private var posed: Bool { open || half }
    private static let halfAngle = Double.pi * 130 / 180

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        if posed {
            guard hingeAngle != nil else {
                XCTFail("\(config) needs XCUIDevice.hinge (the Xcode 27.3 SDK and an iOS 27.3 simulator)")
                throw XCTSkip("no hinge")
            }
            let asked = open ? Double.pi : FlowTests.halfAngle
            XCTAssertEqual(try sweepHinge(to: asked), asked, accuracy: 0.05, "the hinge did not take the pose")
        }
    }

    // MARK: the runner's own launch, activate and terminate, given one more try
    //
    // On the hosted runner XCUITest now and then gives up on an app it starts, brings back or
    // ends, while the simulator did what it was asked: on 2026-12-08 (run 48092289533)
    // SpringBoard had the app in front half a second after `activate()`, and testmanagerd, which
    // had passed on the app's move to the background, never passed on its return, so XCUITest
    // waited 72 s and failed with "Failed to activate … (current state: Running Background)".
    // "Failed to terminate" (2026-12-07) is the same kind. Such a failure of the runner, and only
    // that, is set aside once: the step is done again with a fresh XCUIApplication, and a second
    // failure fails the test as before. Every retry is written to the run directory
    // (`retry-<test>.txt` beside the screenshots), and the run's summary counts them.

    private var retrying: String?
    private var setAside: [String] = []

    override func record(_ issue: XCTIssue) {
        if retrying != nil, FlowTests.runnerGaveUp(issue.compactDescription) {
            setAside.append(issue.compactDescription)
            return
        }
        super.record(issue)
    }

    /// XCUITest's own words when it could not start, bring back or end an app.
    private static func runnerGaveUp(_ said: String) -> Bool {
        ["Failed to launch", "Failed to activate", "Failed to terminate"].contains { said.contains($0) }
    }

    /// `step`, and once more after `again` when XCUITest gave up on it the first time.
    private func once(_ what: String, again: () -> Void = {}, _ step: () -> Void) {
        retrying = what
        setAside = []
        step()
        retrying = nil
        guard let said = setAside.first else { return }
        let test = name.components(separatedBy: " ").last?.trimmingCharacters(in: CharacterSet(charactersIn: "]")) ?? name
        note("retry-\(test)", "\(what): XCUITest gave up once, the step was done again\n\(said)")
        again()
        step()
    }

    private func launch(_ arguments: [String] = ["-fixture", "demo"]) {
        once("launch", again: { app = XCUIApplication() }) {
            app.launchArguments = arguments
            app.launch()
        }
        if posed {
            // Never folded and called open: the inner display's window is far wider than the outer's.
            let w = app.windows.firstMatch.frame
            XCTAssertGreaterThan(max(w.width, w.height), 800, "\(config): the app is not on the inner display (\(Int(w.width))x\(Int(w.height)))")
        }
    }

    /// A screenshot of the step, attached to the result and, when the run names a directory, written there.
    private func shot(_ name: String) {
        let image = upright(XCUIScreen.main.screenshot().image)
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["MUXWAY_SHOTS"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? image.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    /// The capture turned the way the interface stands. On iPhone Duo's inner display the screen's
    /// capture comes as the panel lies, not as the interface is turned (seen on the iOS 27.3
    /// simulator): with the device said to be upright the interface is landscape and the capture
    /// lies on its side. The turn is by the device's orientation, and a quarter turn is made only
    /// when it gives the capture the window's own shape, so a capture that is already upright
    /// (every other device, and the outer display) is left alone.
    private func upright(_ image: UIImage) -> UIImage {
        guard posed, let cg = image.cgImage else { return image }
        let quarters: Int
        switch XCUIDevice.shared.orientation {
        case .portrait: quarters = 1
        case .landscapeRight: quarters = 2
        case .portraitUpsideDown: quarters = 3
        default: quarters = 0
        }
        if quarters == 0 { return image }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        if quarters % 2 == 1 {
            let window = app.windows.firstMatch.frame
            if (window.width > window.height) != (h > w) { return image }
        } else {
            let window = app.windows.firstMatch.frame
            if (window.width > window.height) != (w > h) { return image }
        }
        let size = quarters % 2 == 0 ? CGSize(width: w, height: h) : CGSize(width: h, height: w)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { c in
            c.cgContext.translateBy(x: size.width / 2, y: size.height / 2)
            c.cgContext.rotate(by: CGFloat(quarters) * .pi / 2)
            UIImage(cgImage: cg).draw(in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        }
    }

    // The waits are long on purpose: a hosted runner's simulator is several times slower than a
    // Mac on a desk, and a wait that is met returns at once.
    //
    // An element is resolved from one snapshot of the app's tree (`element(boundBy:)`), not with
    // `firstMatch`: a first-match query walks the tree an element and an attribute at a time,
    // hundreds of calls into the app's main thread, and on a hosted runner such a walk took up
    // to a minute and timed out ("Timed out while evaluating UI query") where a snapshot of the
    // same tree took a fifth of a second (the run logs of 2026-12-07).
    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).element(boundBy: 0) }

    private func wait(_ id: String, _ seconds: TimeInterval = 40, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let e = element(id)
        // Asked once before waiting: `waitForExistence` looks for the first time a second after it
        // is called, a second that every wait for something already there used to spend.
        if e.exists { return e }
        XCTAssertTrue(e.waitForExistence(timeout: seconds), "\(id) did not appear", file: file, line: line)
        return e
    }

    /// A press that takes the keyboard, for the text that is typed next. A press that lands while
    /// the screen is still arriving (a form coming up, a tile being sized) is lost, and `typeText`
    /// then fails with "Neither element nor any descendant has keyboard focus": on the hosted
    /// iPhone of run 48652691732 the form's first field was pressed 0.8 s after it appeared and
    /// never took the keyboard. The focus is waited for, the press is made once more when it does
    /// not come, and `refocus-<test>-<element>.txt` beside the screenshots says so; a second
    /// press that is lost too fails at `typeText` as before.
    private func focus(_ e: XCUIElement, _ id: String) {
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        e.tap()
        // Asked once before waiting: a press returns when the app is idle, most often with the focus.
        if (e.value(forKey: "hasKeyboardFocus") as? Bool) == true { return }
        if XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: focused, object: e)], timeout: 6) == .completed { return }
        let test = name.components(separatedBy: " ").last?.trimmingCharacters(in: CharacterSet(charactersIn: "]")) ?? name
        note("refocus-\(test)-\(id)", "\(id) at \(e.frame) did not take the keyboard in 6 s (keyboards \(app.keyboards.count)): pressed once more")
        e.tap()
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: focused, object: e)], timeout: 10)
    }

    /// The keyboard's first showing on a fresh simulator carries the system's own card ("Speed up
    /// your typing by sliding your finger…", seen on the folded Duo, 2026-12-09) until its
    /// *Continue* is pressed; like an alert, it is the system's and is put away before the test
    /// goes on. Nothing of the app's is pressed here.
    private func settleKeyboard() {
        let card = app.keyboards.buttons["Continue"]
        if card.waitForExistence(timeout: 2) {
            note("keyboard-card", "the keyboard's introduction card was put away")
            card.tap()
        }
    }

    /// Compact width puts the deck away until the bar's keyboard cell brings it; regular width
    /// always shows it. Brings it where it is away, and returns at once where it is not.
    private func openDeck() {
        let until = Date().addingTimeInterval(20)
        while Date() < until {
            if element("line").exists || element("readonly").exists { return }
            let cell = element("bar.Input and keys")
            if cell.exists {
                if (cell.value as? String) != "on" { cell.tap() }
                return
            }
            pause(0.5)
        }
    }

    /// The input line, the deck brought first where it is away.
    private func deckLine(file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        openDeck()
        return wait("line", file: file, line: line)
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
        // Every row says its own directory, shortened; a pane without one says none.
        XCTAssertTrue(element(claude).label.contains(", in ~/…/app, "), element(claude).label)
        XCTAssertTrue(element("pane.alice-laptop/work/1.2").label.contains(", in ~/…/api, "))
        shot("list")
    }

    /// The filter reads the directory, the whole path: a project's path leaves its rows alone.
    func testTheFilterNarrowsTheListByDirectory() {
        launch()
        _ = wait(claude)
        wait("bar.Filter").tap()
        let field = wait("list.filter")
        focus(field, "list.filter")
        field.typeText("src/api")
        XCTAssertTrue(waitGone(claude))
        XCTAssertTrue(element("pane.alice-laptop/work/1.2").exists)
        XCTAssertFalse(element(shell).exists)
        XCTAssertFalse(element("pane.build-box/ci/1.0").exists)
        shot("list-filter-directory")
    }

    func testConnectingByTheForm() {
        launch(["-fixture", "demo", "-screen", "hubs"])
        wait("hubs.add").tap()
        let url = wait("hub.url")
        focus(url, "hub.url")
        url.typeText("hub.example.com")
        let token = element("hub.token")
        focus(token, "hub.token")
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
        focus(url, "hub.url")
        url.typeText("http://hub.example.com")
        let token = element("hub.token")
        focus(token, "hub.token")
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
        let line = deckLine()
        focus(line, "line")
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

    /// A question's answers are a row of the tile's own, between its header and its body: the
    /// body begins under the row and is not covered by it. Two tiles, the first one asking.
    func testAQuestionsRowStandsAboveThePanesBodyNotOverIt() {
        launch(["-fixture", "demo", "-screen", "tiles"])
        let tile = wait("tile.alice-laptop/work/1.0").frame
        let row = wait("choices").frame
        _ = wait("pane.content")
        let bodies = app.descendants(matching: .any).matching(identifier: "pane.content").allElementsBoundByIndex.map(\.frame)
        guard let body = bodies.first(where: { tile.contains(CGPoint(x: $0.midX, y: $0.midY)) }) else {
            return XCTFail("the asking tile has no body (tile \(tile), bodies \(bodies))")
        }
        XCTAssertTrue(tile.contains(CGPoint(x: row.midX, y: row.midY)), "the row is not in the asking tile (\(row) in \(tile))")
        XCTAssertLessThanOrEqual(row.maxY, body.minY + 1, "the row covers the top of the body (\(row) over \(body))")
        XCTAssertGreaterThan(body.height, 60, "the body has no room under the row (\(body))")
        shot("question-row")
    }

    func testAReadOnlyPaneHasNoLine() {
        launch()
        wait("pane.build-box/ci/1.0").tap()
        openDeck()
        _ = wait("readonly")
        XCTAssertFalse(element("line").exists)
        XCTAssertFalse(element("send").exists)
        XCTAssertFalse(element("key.Enter").exists)
    }

    // MARK: the folded screen (the owner's notes of 2026-12-08)

    /// Compact width: the pane runs down to the bottom, the deck put away; the bar's keyboard
    /// cell brings the line, the commands and the keys, and puts them away again.
    func testCompactWidthPutsTheDeckAwayUntilTheKeyboardCellBringsIt() throws {
        launch()
        wait(shell).tap()
        _ = wait("pane.content")
        // Regular width by the window, as the other tests tell it: asking whether the list's row,
        // pushed off the screen, is hittable failed on the hosted folded Duo ("Failed to determine
        // hittability … Activation point invalid", run 48305048659).
        try XCTSkipIf(app.windows.firstMatch.frame.width > 600, "regular width: the deck is out by default beside the list")
        let cell = wait("bar.Input and keys")
        XCTAssertEqual(cell.value as? String, "off")
        XCTAssertFalse(element("line").exists, "the deck is out before it was asked for")
        let window = app.windows.firstMatch.frame, body = element("pane.content").frame
        XCTAssertGreaterThan(body.maxY, window.maxY - 90, "the pane does not run down to the bottom (\(body) in \(window))")
        shot("compact-deck-away")
        cell.tap()
        XCTAssertTrue(wait("line").exists)
        XCTAssertTrue(element("key.Up").exists)
        XCTAssertGreaterThanOrEqual(element("key.Up").frame.width, element("key.C-c").frame.width - 1, "an arrow is narrower than ^C")
        XCTAssertGreaterThanOrEqual(element("key.Up").frame.width, 44)
        shot("compact-deck-out")
        cell.tap()
        XCTAssertTrue(waitGone("line"), "the keyboard cell did not put the deck away")
    }

    /// A tap on the pane's cursor row raises the keyboard and types straight into the pane; a
    /// swipe down puts it away and ends direct typing.
    func testATapOnTheCursorRowTypesStraightIntoThePane() {
        launch(["-fixture", "demo", "-debugRegions", "YES"])
        wait(shell).tap()
        XCTAssertTrue(waitValue("pane.content", contains: "git status"))
        wait("debug.cursorRow").tap()
        XCTAssertTrue(wait("direct", 10).exists, "direct typing did not start")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "no keyboard")
        settleKeyboard()
        app.typeText("ls -la")
        let typed = waitValue("pane.content", contains: "ls -la")
        if !typed { shot("direct-typing-missing") }
        XCTAssertTrue(typed, "the typed text did not reach the pane: direct \(element("direct").exists), keyboards \(app.keyboards.count); \(element("pane.content").value as? String ?? "")")
        shot("direct-typing")
        app.windows.firstMatch.swipeDown()
        XCTAssertTrue(waitGone("direct"), "a swipe down did not end direct typing")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "a swipe down left the keyboard up")
    }

    /// The line's keyboard goes when the pane outside the cursor's row is tapped.
    func testATapOnThePaneOutsideTheLinePutsTheKeyboardAway() {
        launch(["-fixture", "demo", "-debugRegions", "YES"])
        wait(shell).tap()
        XCTAssertTrue(waitValue("pane.content", contains: "git status"))
        let line = deckLine()
        line.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "no keyboard")
        settleKeyboard()
        let body = element("pane.content")
        body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        // What was on screen, kept with the run: the body, the cursor's row and the keyboard.
        note("tap-outside", "body \(body.frame); cursor row \(element("debug.cursorRow").frame); keyboards \(app.keyboards.count) \(app.keyboards.count > 0 ? "\(app.keyboards.element(boundBy: 0).frame)" : "")")
        shot("tap-outside")
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: app.keyboards.firstMatch)], timeout: 10), .completed,
                       "a tap on the pane left the keyboard up")
        XCTAssertFalse(element("direct").exists, "a tap away from the cursor started direct typing")
    }

    /// Two tiles need the room of a regular width: the pane menu offers *Open beside* there only.
    func testOpenBesideIsOfferedOnlyWhereTwoTilesFit() {
        launch()
        let row = wait(claude)
        row.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Open"].waitForExistence(timeout: 10), "no pane menu")
        let regular = app.windows.firstMatch.frame.width > 600
        shot("pane-menu")
        XCTAssertEqual(app.buttons["Open beside"].exists, regular, regular ? "regular width lost Open beside" : "compact width offers Open beside")
    }

    // MARK: what the app-drawn bars owe

    /// The back gesture from the edge, with the system's navigation bar hidden.
    func testTheEdgeSwipeGoesBackToTheList() throws {
        launch()
        wait(shell).tap()
        _ = wait("pane.content")
        // Regular width by the window, as the other tests tell it: asking whether the list's row,
        // pushed off the screen, is hittable failed on the hosted iPhone ("Failed to determine
        // hittability … Activation point invalid", run 48269947534).
        try XCTSkipIf(app.windows.firstMatch.frame.width > 600, "regular width: the list is beside the pane, there is nothing to go back to")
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
        let keys = "bar.Input and keys"
        func large(_ ids: [String]) {
            for id in ids {
                let e = element(id)
                XCTAssertTrue(e.exists, id)
                XCTAssertFalse(e.label.isEmpty, id)
                XCTAssertGreaterThanOrEqual(e.frame.width, 44, id)
                XCTAssertGreaterThanOrEqual(e.frame.height, 44, id)
            }
        }
        // The pane view's own cells: later, the keyboard, and the three dots with the rest.
        large(["bar.Later", keys, "bar.More"])
        XCTAssertFalse(element("bar.Next pane").exists, "the next-pane cell is still in the bar")
        // The sections' cells where the list is on the screen: beside the pane in regular width,
        // after going back in compact width.
        if element("bar.Back").exists { element("bar.Back").tap() }
        _ = wait(shell)
        large(["bar.Panes", "bar.Inbox", "bar.Mail", "bar.Settings"])
        XCTAssertEqual(element("bar.Inbox").value as? String, "2 waiting")
    }

    /// The owner on iPhone Duo (2026-12-24): the sections' cells are wanted only on the list.
    /// With a pane in front they are away and the pane has their room; back brings them in.
    func testTheSectionBarIsAwayWhileThePaneViewHasTheScreen() throws {
        launch()
        _ = wait(shell)
        let sections = ["bar.Panes", "bar.Inbox", "bar.Mail", "bar.Settings"]
        for id in sections { XCTAssertTrue(element(id).exists, "the list: \(id)") }
        let row = element("bar.Panes").frame
        wait(shell).tap()
        _ = wait("pane.content")
        if app.windows.firstMatch.frame.width > 600 {
            // Regular width: the list is beside the pane and the bar with it, until full screen.
            for id in sections { XCTAssertTrue(element(id).exists, "beside the list: \(id)") }
            wait("bar.Full screen").tap()
            XCTAssertTrue(waitGone("bar.Inbox"), "full screen: the section bar is still there")
            shot("sections-away-full")
            wait("bar.Back", 5).tap()
            XCTAssertTrue(wait("bar.Inbox", 5).exists, "the list is back and the section bar is not")
        } else {
            XCTAssertTrue(waitGone("bar.Inbox"), "the pane view: the section bar is still there")
            for id in sections { XCTAssertFalse(element(id).exists, "the pane view: \(id)") }
            // Where the system's bars are a row, the pane has the row the sections stood in.
            if row.width > row.height * 3 || row.minY > app.windows.firstMatch.frame.height * 0.8 {
                XCTAssertGreaterThan(element("pane.content").frame.maxY, row.minY, "the pane did not take the section bar's row")
            }
            shot("sections-away")
            wait("bar.Back", 5).tap()
            XCTAssertTrue(wait("bar.Inbox", 5).exists, "back to the list and the section bar is not")
        }
    }

    /// The next pane is a swipe and a chord; the bar has no cell for it, and the three dots'
    /// menu keeps *Next pane* and *Previous pane* for whoever can do neither.
    func testTheNextPaneIsARowOfTheMenuNotACellOfTheBar() {
        launch()
        wait(shell).tap()
        _ = wait("pane.content")
        XCTAssertFalse(element("bar.Next pane").exists)
        let first = wait("bar.title").label
        wait("bar.More").tap()
        shot("more-menu")
        menuRow("Next pane").tap()
        let until = Date().addingTimeInterval(10)
        while Date() < until, element("bar.title").label == first { pause(0.3) }
        let second = element("bar.title").label
        XCTAssertNotEqual(second, first, "the menu's Next pane did not move the focus")
        wait("bar.More").tap()
        menuRow("Previous pane").tap()
        let back = Date().addingTimeInterval(10)
        while Date() < back, element("bar.title").label != first { pause(0.3) }
        XCTAssertEqual(element("bar.title").label, first, "the menu's Previous pane did not go back")
    }

    /// A row of the open menu by its name. The view's two chords are buttons of the same names,
    /// never on the screen; the menu's row is the one that can be pressed.
    private func menuRow(_ name: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let rows = app.buttons.matching(NSPredicate(format: "label == %@", name))
        let until = Date().addingTimeInterval(8)
        while Date() < until {
            if let row = rows.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable }) { return row }
            pause(0.3)
        }
        XCTFail("no row \(name) in the menu", file: file, line: line)
        return rows.firstMatch
    }

    /// A shell Claude has left: the title still begins with Claude's spark, the command is the
    /// shell's. The pane is a shell, by its name and by the commands above the line.
    func testAShellClaudeHasLeftGetsTheShellsCommands() {
        launch(["-fixture", "left"])
        wait(claude).tap()
        _ = wait("pane.content")
        _ = deckLine()
        XCTAssertTrue(app.buttons["Send git status"].waitForExistence(timeout: 10), "no shell command above the line")
        XCTAssertFalse(app.buttons["Send /clear"].exists, "Claude's commands above a shell's line")
        XCTAssertFalse(app.buttons["Send /compact"].exists)
        shot("shell-after-claude")
    }

    /// The microphone on the line: a clip is dropped, another is heard, and its words stand on
    /// the line, unsent. The microphone is a made-up tone and the transcriber the fixture's.
    func testAClipIsHeardOntoTheLineAndNotSent() {
        launch(["-fixture", "demo", "-uitestClip", "YES"])
        wait(shell).tap()
        _ = wait("pane.content")
        _ = deckLine()
        let mic = wait("clip.record")
        XCTAssertGreaterThanOrEqual(mic.frame.height, 44)
        // Dropped: nothing is heard and the line is as it was.
        mic.tap()
        XCTAssertTrue(wait("clip.meter").exists)
        XCTAssertFalse(element("line").exists, "the line is still there while a clip records")
        shot("clip-recording")
        wait("clip.drop").tap()
        XCTAssertTrue(waitGone("clip.meter"))
        XCTAssertEqual(wait("line").value as? String ?? "", "")
        // Heard: after a second, stopped with the square.
        wait("clip.record").tap()
        _ = wait("clip.meter")
        pause(1.5)
        XCTAssertTrue((element("clip.meter").value as? String ?? "").contains("1 s"), "the seconds do not count: \(element("clip.meter").value ?? "")")
        wait("clip.stop").tap()
        XCTAssertTrue(waitValue("line", contains: "run the tests again"), "the heard words are not on the line")
        XCTAssertFalse((element("pane.content").value as? String ?? "").contains("run the tests again"), "the heard words went to the pane unread")
        shot("clip-heard")
    }

    func testAReadOnlyPaneHasNoMicrophone() {
        launch(["-fixture", "demo", "-uitestClip", "YES"])
        wait("pane.build-box/ci/1.0").tap()
        _ = wait("pane.content")
        openDeck()
        XCTAssertTrue(wait("readonly").exists)
        XCTAssertFalse(element("clip.record").exists)
    }

    /// *Send a photo or video* beside *Send a file*: the picked item to the pane's inbox, its
    /// path onto the line. The system's picker is out of process; the picture here is made up.
    func testAPhotoGoesToThePanesInboxAndItsPathOntoTheLine() {
        launch(["-fixture", "demo", "-uitestPhoto", "YES"])
        wait(shell).tap()
        _ = wait("pane.content")
        _ = deckLine()
        wait("line.options").tap()
        XCTAssertTrue(app.buttons["Send a file"].waitForExistence(timeout: 5))
        shot("line-menu")
        app.buttons["Send a photo or video"].tap()
        XCTAssertTrue(waitValue("line", contains: "~/.muxway/inbox/"), "the photo's path is not on the line")
        XCTAssertFalse((element("pane.content").value as? String ?? "").contains(".muxway/inbox"), "the path was sent")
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

    /// Siri is off until the owner switches it on, and answering by voice cannot be switched on before it.
    func testSiriIsOffUntilSwitchedOnAndAnsweringNeedsReading() {
        launch()
        _ = wait(claude)
        element("bar.Settings").tap()
        let read = wait("siri.read")
        let answer = element("siri.answer")
        // A toggle's value reaches a UI test as the system's "0" and "1", whatever words
        // VoiceOver is given for it.
        func becomes(_ id: String, _ on: Bool) -> Bool {
            let has = NSPredicate(format: "value IN %@", on ? ["1", "on"] : ["0", "off"])
            return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: has, object: element(id))], timeout: 15) == .completed
        }
        XCTAssertTrue(becomes("siri.read", false), "Siri may read before the owner said so")
        XCTAssertTrue(becomes("siri.answer", false), "Siri may answer before the owner said so")
        XCTAssertFalse(answer.isEnabled, "answering by voice was offered while Siri may not even read")
        read.tap()
        XCTAssertTrue(becomes("siri.read", true))
        XCTAssertTrue(answer.isEnabled)
        answer.tap()
        XCTAssertTrue(becomes("siri.answer", true))
        XCTAssertTrue(element("widget.note").exists)
        shot("settings-siri")
        // Reading switched off takes answering with it.
        read.tap()
        XCTAssertTrue(becomes("siri.read", false))
        XCTAssertTrue(becomes("siri.answer", false))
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
        // What the audit finds is kept with the run: its own message names no element.
        var found: [String] = []
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .elementDetection, .trait]) { issue in
            if issue.element?.identifier == "pane.content" { return true }
            let e = issue.element
            found.append("\(issue.compactDescription): \(issue.detailedDescription); element \(e?.identifier ?? "none") '\(e?.label ?? "")' \(e.map { "\($0.elementType.rawValue) \($0.frame)" } ?? "")")
            // Written at once: the failure that follows ends the test where it stands.
            self.note("audit-pane", found.joined(separator: "\n"))
            self.shot("audit-pane")
            return false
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
        _ = deckLine()
        XCTAssertTrue(element("send").isHittable)
    }

    // MARK: iPhone Duo open and part-folded (the duo-open and duo-half configurations; skipped everywhere else)

    private var landscape: Bool {
        let f = app.windows.firstMatch.frame
        return f.width > f.height
    }

    /// Turns the device until the window has the shape asked for, and says whether it took it.
    /// Which device orientation gives which interface is the device's own business: on iPhone
    /// Duo's inner display an upright device has a landscape interface, and turned left a
    /// portrait one, the other way round from an ordinary iPhone. So both are tried.
    @discardableResult
    private func turn(landscape want: Bool) -> Bool {
        if landscape == want { return true }
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            pause(2)
            if landscape == want { return true }
        }
        return false
    }

    private func pause(_ seconds: TimeInterval) {
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(value: false), object: nil)], timeout: seconds)
    }

    private func shape() -> String { landscape ? "landscape" : "portrait" }

    /// Sets the hinge where the SDK can (`XCUIDevice.hinge`, which Xcode 27.3 adds; reached by
    /// name so that 27.2 still compiles this). False today: the pose the device is in is used.
    @discardableResult
    private func setHinge(radians: Double) -> Bool {
        let device = XCUIDevice.shared
        guard device.responds(to: Selector(("hinge"))), let hinge = device.value(forKey: "hinge") as? NSObject,
              hinge.responds(to: Selector(("setAngle:"))) else { return false }
        hinge.setValue(radians, forKey: "angle")
        return true
    }

    /// The hinge's angle in radians as the SDK reports it, or nil where there is no such API.
    private var hingeAngle: Double? {
        let device = XCUIDevice.shared
        guard device.responds(to: Selector(("hinge"))), let hinge = device.value(forKey: "hinge") as? NSObject else { return nil }
        return (hinge.value(forKey: "angle") as? NSNumber)?.doubleValue
    }

    /// Moves the hinge to `radians` in steps, not in one jump, and says what angle it read back.
    @discardableResult
    private func sweepHinge(to radians: Double) throws -> Double {
        guard let from = hingeAngle else { throw XCTSkip("this SDK or device has no XCUIDevice.hinge") }
        if abs(from - radians) < 0.01 { return from }
        let steps = 12
        for i in 1...steps {
            XCTAssertTrue(setHinge(radians: from + (radians - from) * Double(i) / Double(steps)))
            _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(value: false), object: nil)], timeout: 0.25)
        }
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(value: false), object: nil)], timeout: 3)
        return hingeAngle ?? -1
    }

    private func note(_ name: String, _ text: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["MUXWAY_SHOTS"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? text.write(toFile: dir + "/\(name).txt", atomically: true, encoding: .utf8)
        }
    }

    /// The proof that a script can open and close the simulator: run one step at a time by
    /// scripts/mac-hinge-proof.sh (`MUXWAY_HINGE` names the step), which looks at the displays
    /// from outside between the steps. Skipped in every ordinary run.
    func testHingeStep() throws {
        let step = ProcessInfo.processInfo.environment["MUXWAY_HINGE"] ?? ""
        try XCTSkipIf(step.isEmpty, "not a hinge proof run")
        let before = hingeAngle
        let target: Double = step == "open" ? .pi : step == "half" ? .pi * 130 / 180 : 0
        let after = try sweepHinge(to: target)
        launch(["-fixture", "demo", "-screen", "tiles"])
        _ = wait("tile.alice-laptop/work/1.0")
        let w = app.windows.firstMatch.frame
        note("hinge-\(step)", "step \(step): angle before \(before.map { String($0) } ?? "nil"), asked \(target), read back \(after), window \(Int(w.width))x\(Int(w.height)), list beside the pane: \(element(shell).exists && element("pane.content").exists)")
        XCTAssertEqual(after, target, accuracy: 0.05)
    }

    func testOpenTheListStandsBesideThePaneAndThereIsNothingToGoBackTo() throws {
        try XCTSkipUnless(posed, "not an open or part-folded configuration")
        launch(["-fixture", "demo", "-screen", "pane"])
        _ = wait("pane.content")
        var seen: [String] = []
        for want in [true, false] {
            // An orientation the simulator does not take is not tested, and the name says which one was.
            guard turn(landscape: want) else { continue }
            XCTAssertTrue(wait(shell).isHittable, "\(shape()): the list is not beside the pane")
            XCTAssertFalse(element("bar.Back").exists, "regular width has nothing to go back to")
            XCTAssertFalse(element("tab.alice-laptop/work/1.1").exists, "the list is the strip in regular width")
            // Beside, not over: the pane's text begins where the list ends.
            XCTAssertGreaterThanOrEqual(element("pane.content").frame.minX, element(shell).frame.maxX - 1, "\(shape()): the list lies over the pane")
            seen.append(shape())
            shot("open-\(shape())-pane")
        }
        note("orientations-pane", "orientations seen: \(seen.joined(separator: ", "))")
        XCTAssertEqual(seen.count, 2, "one orientation was not taken: \(seen)")
        turn(landscape: true)
    }

    func testOpenTwoTilesStandSideBySide() throws {
        try XCTSkipUnless(posed, "not an open or part-folded configuration")
        launch(["-fixture", "demo", "-screen", "tiles", "-debugRegions", "YES"])
        var seen: [String] = []
        for want in [true, false] {
            guard turn(landscape: want) else { continue }
            let a = wait("tile.alice-laptop/work/1.0").frame, b = wait("tile.alice-laptop/work/1.1").frame
            let window = app.windows.firstMatch.frame
            // A split is full screen: the list is put away (testASplitPutsTheListAway… has the toggle).
            XCTAssertTrue(waitListAway(), "\(shape()): the list is still beside a split")
            // With the list in again the tiles begin where it ends.
            element("bar.Full screen").tap()
            let list = wait(shell, 5).frame
            let a2 = wait("tile.alice-laptop/work/1.0").frame, b2 = wait("tile.alice-laptop/work/1.1").frame
            for (name, tile) in [("first", a2), ("second", b2)] {
                XCTAssertGreaterThanOrEqual(tile.minX, list.maxX - 1, "\(shape()): with the list in, the \(name) tile lies under it")
                XCTAssertGreaterThan(tile.width, 100, "\(shape()): with the list in, the \(name) tile is a sliver")
            }
            element("bar.Full screen").tap()
            XCTAssertTrue(waitListAway(), "\(shape()): the toggle did not put the list away again")
            // What the layout was given and what it answered, kept with the run.
            let said = wait("debug.regions").value as? String ?? ""
            note("layout-\(config)-\(shape())", "\(said); tile frames on screen \(a) \(b); with the list in \(a2) \(b2), list row \(list); window \(window)")
            XCTAssertFalse(a.intersects(b.insetBy(dx: 2, dy: 2)), "\(shape()): the tiles overlap")
            XCTAssertEqual(a.minY, b.minY, accuracy: 4, "\(shape()): a row of two")
            // Neither tile off the screen, neither a sliver.
            for (name, tile) in [("first", a), ("second", b)] {
                XCTAssertLessThanOrEqual(tile.maxX, window.maxX + 1, "\(shape()): the \(name) tile runs off the screen (\(said))")
                XCTAssertGreaterThan(tile.width, 100, "\(shape()): the \(name) tile is a sliver (\(said))")
            }
            // No active fold among the tiles: equal shares are equal widths.
            if !said.contains(" on;") && !said.hasSuffix(" on") {
                XCTAssertEqual(a.width, b.width, accuracy: 4, "\(shape()): equal shares, unequal tiles (\(said))")
            }
            seen.append(shape())
            shot("open-\(shape())-tiles")
        }
        XCTAssertEqual(seen.count, 2, "one orientation was not taken: \(seen)")
        turn(landscape: true)
    }

    /// The owner's folded Duo, 2026-12-28: the bars were a row at the top and one at the bottom,
    /// and the column the system keeps free at the right stood empty. With no screen reporting
    /// its edge (`-uitestNoEdge`) the bars stand in that column all the same, on the list and
    /// in a pane.
    func testTheBarsStandInTheSystemsColumnWithNoEdgeReported() throws {
        launch(["-fixture", "demo", "-debugRegions", "YES", "-uitestNoEdge", "YES"])
        _ = wait(claude)
        let (e, said) = edges()
        try XCTSkipUnless(e.safe.right >= 56 && e.safe.left == 0, "the window keeps no side free here (\(said))")
        let panes = element("bar.Panes").frame, inbox = element("bar.Inbox").frame, search = element("bar.Filter").frame
        XCTAssertEqual(panes.minX, inbox.minX, accuracy: 2, "the sections are a column")
        XCTAssertGreaterThanOrEqual(panes.minX, e.size.width - e.safe.right - 1, "the sections stand in the room the system keeps free (\(said))")
        XCTAssertGreaterThanOrEqual(search.minX, e.size.width - e.safe.right - 1, "the actions stand there too")
        shot("no-edge-list")
        wait(claude).tap()
        _ = deckLine()
        XCTAssertGreaterThanOrEqual(element("bar.Later").frame.minX, e.size.width - e.safe.right - 1, "the pane's actions stand in the column")
        shot("no-edge-pane")
    }

    /// Where the app's bars stand on the inner display: at the side in landscape, in rows in
    /// portrait, as Apple's page says the system stands its own.
    func testOpenTheBarsStandWhereTheSystemStandsItsOwn() throws {
        try XCTSkipUnless(posed, "not an open or part-folded configuration")
        launch()
        _ = wait(claude)
        var seen: [String] = []
        // The shape the window has is what is tested: first as found, then again whenever asking
        // for another orientation really changed it (on iPhone Duo the call may change nothing).
        func check() {
            _ = wait(claude)
            let shape = landscape ? "landscape" : "portrait"
            if seen.contains(shape) { return }
            let window = app.windows.firstMatch.frame
            let panes = element("bar.Panes").frame, inbox = element("bar.Inbox").frame
            if landscape {
                XCTAssertEqual(panes.minX, inbox.minX, accuracy: 2, "landscape: the sections are a column")
                XCTAssertGreaterThan(panes.minX, window.width * 0.8, "landscape: the column is at the trailing side")
            } else {
                XCTAssertEqual(panes.minY, inbox.minY, accuracy: 2, "portrait: the sections are a row")
                XCTAssertGreaterThan(panes.minY, window.height * 0.8, "portrait: the row is at the bottom")
            }
            seen.append(shape)
            shot("\(config)-bars-\(shape)")
        }
        check()
        for want in [true, false] {
            turn(landscape: want)
            check()
        }
        turn(landscape: true)
        // Which orientations this run really had: the other one is not verified by it.
        let note = XCTAttachment(string: "orientations seen: \(seen.joined(separator: ", "))")
        note.name = "orientations"
        note.lifetime = .keepAlways
        add(note)
        XCTAssertFalse(seen.isEmpty)
    }

    /// The fold as the system reports it to the tiles' view, against the screen: its frame is
    /// in the view's own coordinates, lies across the middle of the display, and is inactive
    /// while the device is flat. Nothing of a tile's header lies under a camera's region.
    func testOpenTheFoldIsReportedInTheViewsOwnCoordinates() throws {
        try XCTSkipUnless(posed, "not an open or part-folded configuration")
        launch(["-fixture", "demo", "-screen", "tiles", "-debugRegions", "YES"])
        let area = wait("debug.regions")
        let said = area.value as? String ?? ""
        let attachment = XCTAttachment(string: said)
        attachment.name = "regions"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["MUXWAY_SHOTS"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? said.write(toFile: dir + "/regions.txt", atomically: true, encoding: .utf8)
        }
        let window = app.windows.firstMatch.frame
        let divisions = said.components(separatedBy: "; ").filter { $0.hasPrefix("division ") }
        // Fully open the division is inactive and the system may report none at all: then there is
        // nothing to place, and the layout must not have assumed one (the tiles test covers that).
        guard let division = divisions.first else { throw XCTSkip("\(config): no division region is reported (\(said))") }
        let fields = division.split(separator: " ")
        let n = fields[1].split(separator: ",").compactMap { Double($0) }
        XCTAssertEqual(n.count, 4, said)
        if open { XCTAssertEqual(String(fields[2]), "off", "flat open: the fold is inactive (\(said))") }
        if half { XCTAssertEqual(String(fields[2]), "on", "part-folded: the fold is active (\(said))") }
        let vertical = n[3] >= n[2]
        if vertical {
            XCTAssertEqual(Double(area.frame.minX) + n[0] + n[2] / 2, Double(window.midX), accuracy: 12, "the fold is not at the screen's middle: \(said), area \(area.frame)")
        } else {
            XCTAssertEqual(Double(area.frame.minY) + n[1] + n[3] / 2, Double(window.midY), accuracy: 12, "the fold is not at the screen's middle: \(said), area \(area.frame)")
        }
    }

    /// Part-folded, both ways up: no tile lies in the fold. The fold is the 40 pt strip across
    /// the middle of the inner display (what the system reported to a view that spans it:
    /// `division 455,0,40,669 on` of a 951 pt window), and wherever a division is reported
    /// active inside the tiles' own view, that region too. On its side a split is full screen and
    /// its two tiles span the fold, which is then reported inside the tiles' view and takes the
    /// root divider; seated, the tiles end above it and the deck stands below. The note of each
    /// orientation says what was reported.
    func testHalfNoTileLiesInTheFold() throws {
        try XCTSkipUnless(half, "not the part-folded configuration")
        launch(["-fixture", "demo", "-screen", "tiles", "-debugRegions", "YES"])
        var seen: [String] = []
        for want in [true, false] {
            guard turn(landscape: want) else { continue }
            let area = wait("debug.regions")
            let said = area.value as? String ?? ""
            let window = app.windows.firstMatch.frame
            let middle = landscape ? CGRect(x: window.midX - 20, y: window.minY, width: 40, height: window.height)
                                   : CGRect(x: window.minX, y: window.midY - 20, width: window.width, height: 40)
            var folds = [middle]
            for division in said.components(separatedBy: "; ") where division.hasPrefix("division ") && division.hasSuffix(" on") {
                let n = division.split(separator: " ")[1].split(separator: ",").compactMap { Double($0) }
                guard n.count == 4 else { continue }
                folds.append(CGRect(x: Double(area.frame.minX) + n[0], y: Double(area.frame.minY) + n[1], width: n[2], height: n[3]))
            }
            let tiles = ["tile.alice-laptop/work/1.0", "tile.alice-laptop/work/1.1"].map { (id: $0, frame: wait($0).frame) }
            note("regions-half-\(shape())", "\(said); area \(area.frame); window \(window); the fold \(folds); tiles \(tiles.map(\.frame)); active divisions inside the tiles' view: \(folds.count - 1)")
            for fold in folds {
                for tile in tiles {
                    XCTAssertFalse(tile.frame.intersects(fold.insetBy(dx: 1, dy: 1)), "\(shape()): \(tile.id) \(tile.frame) lies in the fold \(fold)")
                }
            }
            // Seated, the line and its keys stand below the fold, not in it.
            if !landscape, element("line").exists {
                XCTAssertFalse(element("line").frame.intersects(middle.insetBy(dx: 1, dy: 1)), "the input line lies in the fold")
            }
            seen.append(shape())
            shot("\(config)-tiles-regions-\(shape())")
        }
        XCTAssertEqual(seen.count, 2, "one orientation was not taken: \(seen)")
        turn(landscape: true)
    }

    /// u3: closed to open and back with a pane open and a line half typed. The tiles, the focus
    /// and the line are one model, so folding loses none of them.
    func testFoldingAndUnfoldingKeepsThePaneAndTheHalfTypedLine() throws {
        try XCTSkipUnless(open, "needs the hinge: the open configuration")
        try sweepHinge(to: 0)
        app.launchArguments = ["-fixture", "demo"]
        app.launch()
        wait(shell).tap()
        XCTAssertTrue(waitValue("pane.content", contains: "git status"))
        let line = deckLine()
        focus(line, "line")
        line.typeText("echo half")
        shot("u3-1-closed-typed")
        try sweepHinge(to: .pi)
        XCTAssertTrue(waitValue("line", contains: "echo half"), "the half-typed line was lost on opening")
        XCTAssertTrue(waitValue("pane.content", contains: "git status"), "the pane was lost on opening")
        XCTAssertTrue(wait(shell).exists, "open: the list is beside the pane")
        let w = app.windows.firstMatch.frame
        XCTAssertGreaterThan(max(w.width, w.height), 800, "not on the inner display after opening")
        shot("u3-2-open")
        try sweepHinge(to: 0)
        XCTAssertTrue(waitValue("line", contains: "echo half"), "the half-typed line was lost on closing")
        XCTAssertTrue(waitValue("pane.content", contains: "git status"), "the pane was lost on closing")
        shot("u3-3-closed-again")
    }

    /// Every main screen in this pose, for the eye: amber, and the list and the pane in all three themes.
    func testPoseScreens() throws {
        try XCTSkipUnless(posed, "not an open or part-folded configuration")
        var screens = [("list", "amber"), ("pane", "amber"), ("tiles", "amber"), ("inbox", "amber"), ("mail", "amber"), ("settings", "amber")]
        if open { screens += [("list", "green"), ("pane", "green"), ("list", "paper"), ("pane", "paper")] }
        var seen: [String] = []
        launch()
        for want in [true, false] {
            guard turn(landscape: want) else { continue }
            seen.append(shape())
            for (screen, theme) in screens {
                launch(["-fixture", "demo", "-screen", screen, "-theme", theme])
                // The title, not a section's cell: those are away where the pane view has the screen.
                _ = wait("bar.title")
                pause(3)
                XCTAssertEqual(landscape, want, "the orientation did not hold over a launch")
                shot("\(config)-\(shape())-\(screen)-\(theme)")
            }
        }
        note("orientations-screens", "orientations seen: \(seen.joined(separator: ", "))")
        turn(landscape: true)
    }

    // MARK: the device's edges, full screen, the input line (the owner's first run on a device, 2026-12-07)

    /// Whether the list is on the screen to be pressed: in compact width a pushed pane leaves the
    /// list's rows in the tree, under the pane and not hittable.
    private func listShown() -> Bool { element(shell).exists && element(shell).isHittable }

    private func waitListAway(_ seconds: TimeInterval = 5) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if !listShown() { return true }
            pause(0.5)
        }
        return !listShown()
    }

    /// What the app reports of the window (`debug.edges`): its size, the safe area, the safe
    /// area with the corners taken in across and down, the corners' radii and the occlusions.
    private struct Edges {
        var size = CGSize.zero
        var safe = UIEdgeInsets.zero, across = UIEdgeInsets.zero, down = UIEdgeInsets.zero
        var radii: [CGFloat]?
        var occlusions: [CGRect] = []
    }

    private func edges() -> (Edges, String) {
        let said = wait("debug.edges").value as? String ?? ""
        var e = Edges()
        func numbers(_ s: Substring) -> [CGFloat] { s.split(whereSeparator: { $0 == "," || $0 == "x" }).compactMap { Double($0).map { CGFloat($0) } } }
        func insets(_ n: [CGFloat]) -> UIEdgeInsets { n.count == 4 ? UIEdgeInsets(top: n[0], left: n[1], bottom: n[2], right: n[3]) : .zero }
        for part in said.components(separatedBy: "; ") {
            let f = part.split(separator: " ")
            guard f.count >= 2 else { continue }
            switch f[0] {
            case "window": let n = numbers(f[1]); if n.count == 2 { e.size = CGSize(width: n[0], height: n[1]) }
            case "safe": e.safe = insets(numbers(f[1]))
            case "across": e.across = insets(numbers(f[1]))
            case "down": e.down = insets(numbers(f[1]))
            case "radii": e.radii = numbers(f[1])
            case "occlusion":
                let n = numbers(f[1])
                if n.count == 4, f.count > 2, f[2] == "on" { e.occlusions.append(CGRect(x: n[0], y: n[1], width: n[2], height: n[3])) }
            default: break
            }
        }
        return (e, said)
    }

    /// Whether a point lies inside the window's rounded outline (radii: top-left, top-right,
    /// bottom-left, bottom-right, as `debug.edges` says them).
    private func insideTheOutline(_ p: CGPoint, _ e: Edges) -> Bool {
        guard let r = e.radii, r.count == 4 else { return true }
        let w = e.size.width, h = e.size.height
        let corners: [(CGFloat, CGPoint)] = [(r[0], CGPoint(x: r[0], y: r[0])), (r[1], CGPoint(x: w - r[1], y: r[1])),
                                             (r[2], CGPoint(x: r[2], y: h - r[2])), (r[3], CGPoint(x: w - r[3], y: h - r[3]))]
        for (radius, c) in corners where radius > 0 {
            let inCornerSquare = (p.x < radius || p.x > w - radius) && (p.y < radius || p.y > h - radius)
            let sameCorner = (c.x < w / 2) == (p.x < w / 2) && (c.y < h / 2) == (p.y < h / 2)
            if inCornerSquare && sameCorner && hypot(p.x - c.x, p.y - c.y) > radius + 0.5 { return false }
        }
        return true
    }

    /// Fails when the element's frame lies outside the safe area, under one of the display's
    /// corners or under an active occlusion (a camera, the sensors). A cell of the bars' side
    /// column stands where the system stands its own bars, beside the safe area: it is held to
    /// the window, the corners' outline and the occlusions alone.
    private func checkClear(_ name: String, _ f: CGRect, _ e: Edges, _ said: String, column: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let window = CGRect(origin: .zero, size: e.size)
        XCTAssertTrue(window.insetBy(dx: -1, dy: -1).contains(f), "\(shape()): \(name) \(f) runs off the window \(window) (\(said))", file: file, line: line)
        if !column {
            let safe = window.inset(by: e.safe).insetBy(dx: -1, dy: -1)
            XCTAssertTrue(safe.contains(f), "\(shape()): \(name) \(f) is outside the safe area \(safe) (\(said))", file: file, line: line)
            let across = window.inset(by: e.across).insetBy(dx: -1, dy: -1), down = window.inset(by: e.down).insetBy(dx: -1, dy: -1)
            XCTAssertTrue(across.contains(f) || down.contains(f),
                          "\(shape()): \(name) \(f) lies under a corner: in neither \(across) nor \(down) (\(said))", file: file, line: line)
        } else {
            // The column's cells end above the bottom edge's corner as the system's own would.
            let down = window.inset(by: UIEdgeInsets(top: e.down.top, left: 0, bottom: e.down.bottom, right: 0)).insetBy(dx: -1, dy: -1)
            XCTAssertTrue(down.contains(f), "\(shape()): \(name) \(f) of the side column lies under a corner, outside \(down) (\(said))", file: file, line: line)
        }
        let points = [CGPoint(x: f.minX + 1, y: f.minY + 1), CGPoint(x: f.maxX - 1, y: f.minY + 1), CGPoint(x: f.minX + 1, y: f.maxY - 1), CGPoint(x: f.maxX - 1, y: f.maxY - 1)]
        XCTAssertTrue(points.allSatisfy { insideTheOutline($0, e) }, "\(shape()): \(name) \(f) runs past the display's rounded corner (\(said))", file: file, line: line)
        for o in e.occlusions {
            XCTAssertFalse(f.intersects(o.insetBy(dx: 1, dy: 1)), "\(shape()): \(name) \(f) lies under an occlusion \(o) (\(said))", file: file, line: line)
        }
    }

    /// The elements of one screen that carry meaning, with the part of each that is on screen: a
    /// list row is its drawn box (`frame.pane.…`, `-debugFrames` alone: the row's own element is
    /// the list's whole cell, edge to edge), cut by the list's own frame where the list scrolls
    /// it away; a question's row is cut by its tile. The strip's tabs are left out: they scroll
    /// sideways under the strip's own edge by design.
    private func meaningful(rows: Bool) -> [(String, CGRect)] {
        let q = app.descendants(matching: .any)
        let ids = rows
            ? NSPredicate(format: "identifier BEGINSWITH 'bar.' OR identifier BEGINSWITH 'frame.' OR identifier BEGINSWITH 'header.' OR identifier IN {'line', 'line.box', 'send', 'choices'}")
            : NSPredicate(format: "identifier BEGINSWITH 'bar.' OR identifier BEGINSWITH 'header.' OR identifier IN {'line', 'line.box', 'send', 'choices'}")
        let list = app.collectionViews.count > 0 ? app.collectionViews.element(boundBy: 0).frame : .null
        // A question's row scrolls sideways inside its tile and is cut by it, as a row by the list:
        // across, by the width of its tile's header (the row's own element is its scrolled content).
        let headers = q.matching(NSPredicate(format: "identifier BEGINSWITH 'header.'")).allElementsBoundByIndex.map(\.frame)
        var out: [(String, CGRect)] = []
        for el in q.matching(ids).allElementsBoundByIndex {
            let id = el.identifier, f = el.frame
            if f.isEmpty { continue }
            var shown = id.hasPrefix("frame.") && !list.isNull ? f.intersection(list) : f
            if id == "choices" {
                // The header just above the row, the one whose width it overlaps most.
                func overlap(_ h: CGRect) -> CGFloat { h.maxY <= f.minY + 2 ? max(min(h.maxX, f.maxX) - max(h.minX, f.minX), 0) : 0 }
                if let header = headers.max(by: { overlap($0) < overlap($1) }), overlap(header) > 0 {
                    shown = CGRect(x: max(f.minX, header.minX), y: f.minY, width: min(f.maxX, header.maxX) - max(f.minX, header.minX), height: f.height)
                }
            }
            if shown.isNull || shown.width < 2 || shown.height < 2 { continue }
            out.append((id, shown))
        }
        return out
    }

    /// The owner's first run on a device: the title's first letter lay under the top corner, the
    /// list's last rows and the bottom left under the bottom corner. Every element that carries
    /// meaning (the title, the list's rows, the tiles' headers, the strip, the line, the bars'
    /// cells) lies inside the safe area, clear of the display's corners and of an occlusion, on
    /// the list, a pane and two tiles, in each orientation the configuration takes.
    func testNothingMeaningfulLiesUnderACornerOrOutsideTheSafeArea() throws {
        var seen: [String] = []
        launch(["-fixture", "demo", "-debugRegions", "YES", "-debugFrames", "YES"])
        let startedLandscape = landscape
        // Turned back however the test ends: the next test on this simulator starts as this one did.
        addTeardownBlock { [self] in turn(landscape: posed ? true : startedLandscape) }
        for screen in ["list", "pane", "tiles"] {
            launch(["-fixture", "demo", "-screen", screen, "-debugRegions", "YES", "-debugFrames", "YES"])
            for want in [startedLandscape, !startedLandscape] {
                // An orientation the device does not take is not tested; the note says which were.
                guard turn(landscape: want) else { continue }
                if screen == "list" { _ = wait(claude) } else { _ = deckLine() }
                pause(1)
                let (e, said) = edges()
                // The list's rows where the list is on the screen: alone, or beside the pane.
                let found = meaningful(rows: screen == "list" || listShown())
                note("edges-\(config.isEmpty ? "device" : config)-\(shape())-\(screen)", "\(said)\n" + found.map { "\($0.0) \($0.1)" }.joined(separator: "\n"))
                XCTAssertGreaterThan(e.size.width, 0, "no edges reported: \(said)")
                // The sections' cells on the list; in the pane view they may be away (full screen,
                // compact width), and the view's own cells are what must be there.
                for must in ["bar.title"] + (screen == "list" ? ["bar.Panes", "frame." + claude] : ["bar.Later", "line", "send"]) {
                    XCTAssertTrue(found.contains { $0.0 == must }, "\(shape()) \(screen): \(must) is not on the screen")
                }
                // The side column: the bars' cells at the trailing side, in a column.
                func cell(_ ids: [String]) -> CGRect { ids.compactMap { id in found.first { $0.0 == id }?.1 }.first ?? .zero }
                let panes = cell(["bar.Panes", "bar.Later"]), inbox = cell(["bar.Inbox", "bar.Input and keys"])
                let column = panes != .zero && abs(panes.minX - inbox.minX) < 2 && panes.minX > e.size.width * 0.6
                for (id, f) in found { checkClear(id, f, e, said, column: column && id.hasPrefix("bar.") && id != "bar.title" && f.minX > e.size.width * 0.6) }
                seen.append("\(screen) \(shape())")
                shot("edges-\(config.isEmpty ? "device" : config)-\(shape())-\(screen)")
            }
        }
        note("edges-seen", seen.joined(separator: ", "))
    }

    /// The owner's decision of 2026-12-07: a split puts the list away so the tiles have the whole
    /// width, and a full-screen toggle in the bar brings it in and puts it away again. In regular
    /// width the back cell and the swipe from the leading edge bring it in as well. Compact
    /// width has no list beside the view: the tiles have the width there already, and no toggle.
    func testASplitPutsTheListAwayAndTheToggleBringsItBack() throws {
        launch(["-fixture", "demo", "-screen", "tiles"])
        let first = "tile.alice-laptop/work/1.0", second = "tile.alice-laptop/work/1.1"
        for want in posed ? [true, false] : [landscape] {
            guard turn(landscape: want) else { continue }
            let window = app.windows.firstMatch.frame
            func spansTheWidth(_ why: String) {
                let span = wait(first).frame.union(wait(second).frame)
                XCTAssertLessThanOrEqual(span.minX, window.minX + 64, "\(shape()) \(why): the tiles do not begin at the leading side (\(span) in \(window))")
                XCTAssertGreaterThan(span.width, window.width * 0.75, "\(shape()) \(why): the tiles do not span the width (\(span) in \(window))")
            }
            _ = wait(first)
            XCTAssertTrue(waitListAway(), "\(shape()): the list is beside a split")
            spansTheWidth("split")
            XCTAssertTrue(element("tab.alice-laptop/work/1.1").exists, "\(shape()): no strip without the list")
            let toggle = element("bar.Full screen")
            guard posed else {
                XCTAssertFalse(toggle.exists, "compact width: there is no list to put away")
                shot("full-\(config.isEmpty ? "device" : config)-split")
                continue
            }
            XCTAssertEqual(toggle.value as? String, "on")
            XCTAssertGreaterThanOrEqual(toggle.frame.width, 44)
            XCTAssertGreaterThanOrEqual(toggle.frame.height, 44)
            shot("full-\(config)-\(shape())-1-split")
            // The toggle: the list in, beside the tiles.
            toggle.tap()
            XCTAssertTrue(wait(shell, 5).isHittable, "\(shape()): the toggle did not bring the list in")
            XCTAssertEqual(element("bar.Full screen").value as? String, "off")
            XCTAssertGreaterThanOrEqual(wait(first).frame.minX, element(shell).frame.maxX - 1, "\(shape()): the tiles do not begin after the list")
            XCTAssertFalse(element("bar.Back").exists, "\(shape()): the list is in, nothing to go back to")
            shot("full-\(config)-\(shape())-2-list-in")
            // Again: away.
            element("bar.Full screen").tap()
            XCTAssertTrue(waitListAway(), "\(shape()): the toggle did not put the list away again")
            spansTheWidth("toggled again")
            XCTAssertEqual(element("bar.Full screen").value as? String, "on")
            shot("full-\(config)-\(shape())-3-away-again")
            // The back cell brings the list in.
            wait("bar.Back", 5).tap()
            XCTAssertTrue(wait(shell, 5).isHittable, "\(shape()): back did not bring the list in")
            element("bar.Full screen").tap()
            XCTAssertTrue(waitListAway())
            // So does the swipe from the leading edge: from the first tile's leading edge, which is
            // the window's in full screen (a coordinate of the window is turned with the device on
            // the open Duo's inner display, one of a tile is not).
            let tile = wait(first)
            XCTAssertLessThanOrEqual(tile.frame.minX, 8, "\(shape()): the first tile is not at the leading edge")
            tile.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.5)).withOffset(CGVector(dx: 12, dy: 0))
                .press(forDuration: 0.1, thenDragTo: tile.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)),
                       withVelocity: .default, thenHoldForDuration: 0.1)
            XCTAssertTrue(wait(shell, 5).isHittable, "\(shape()): the edge swipe did not bring the list in")
            shot("full-\(config)-\(shape())-4-swiped-back")
            element("bar.Full screen").tap()
            XCTAssertTrue(waitListAway())
        }
        guard posed else { return }
        // One pane: the list stays beside it, and the toggle puts it away and back.
        launch(["-fixture", "demo", "-screen", "pane"])
        _ = wait("pane.content")
        XCTAssertTrue(wait(shell, 5).isHittable, "one pane: the list is beside it")
        XCTAssertEqual(element("bar.Full screen").value as? String, "off")
        element("bar.Full screen").tap()
        XCTAssertTrue(waitListAway(), "one pane: the toggle did not put the list away")
        XCTAssertGreaterThan(element("pane.content").frame.width, app.windows.firstMatch.frame.width * 0.75, "one pane in full screen does not span the width")
        shot("full-\(config)-\(shape())-5-one-pane")
        element("bar.Full screen").tap()
        XCTAssertTrue(wait(shell, 5).isHittable)
        turn(landscape: true)
    }

    /// The owner's first run on a device: "I didn't see where to click". The line is a box with
    /// its prompt inside, at least 44 pt tall, in each theme, and a press on the box's margin
    /// takes the keyboard as a press on the text does.
    func testTheInputLineIsABoxThatSaysWhereToType() throws {
        for theme in ["amber", "green", "paper"] {
            launch(["-fixture", "demo", "-screen", "pane", "-theme", theme])
            let line = deckLine(), box = wait("line.box")
            XCTAssertGreaterThanOrEqual(box.frame.height, 44, "\(theme): the box is under 44 pt")
            XCTAssertGreaterThanOrEqual(line.frame.height, 44, "\(theme): the line is under 44 pt")
            XCTAssertTrue(box.frame.insetBy(dx: -1, dy: -1).contains(line.frame), "\(theme): the line \(line.frame) is not inside its box \(box.frame)")
            XCTAssertGreaterThan(box.frame.width, 120, "\(theme): the box is too narrow to type in")
            shot("line-\(theme)")
        }
        let line = deckLine(), box = wait("line.box")
        box.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 6, dy: 0)).tap()
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: focused, object: line)], timeout: 10), .completed,
                       "a press on the box's prompt did not take the keyboard")
        line.typeText("ls")
        XCTAssertTrue(waitValue("line", contains: "ls"))
        shot("line-typing")
    }

    /// The owner's device: "Background task still not ended after expiration handlers were
    /// called … taskName = muxway.follow … This app will likely be terminated by the system"
    /// (Xcode's console, 2026-12-08). The app is left for longer than the time iOS grants it (about
    /// 30 s) and brought back: it is still the same process, follows its hubs again and types into
    /// the pane. While it is away the app ends the task itself at its own limit (25 s); the run's
    /// console check (s18) fails the configuration if UIKit said the task was open past 30 s or
    /// still open after its expiration handler. (Under XCUITest the simulator never called the
    /// expiration handler: the handler itself is proven by GraceTests.)
    func testLeavingTheAppForLongerThanItsGraceAndComingBackStillFollows() {
        launch(["-fixture", "demo", "-screen", "pane", "-debugRegions", "YES"])
        _ = wait("pane.content")
        XCTAssertTrue(waitValue("debug.follow", contains: "following"), "the app does not follow its hubs")
        // Which process this is: an app that iOS ended while it was away comes back as another.
        let process = (element("debug.follow").value as? String)?.components(separatedBy: ", ").last ?? ""
        XCTAssertTrue(process.hasPrefix("process "), "debug.follow names no process")
        // The home button leaves the app on the iPhone; on the iPhone Duo simulator it left the app
        // in front (2026-12-08), so there another app is brought to the front instead.
        XCUIDevice.shared.press(.home)
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        // Settings once was launched and never took the front of the folded Duo's outer display
        // (hosted run 48201591152: SpringBoard's cover switcher got the events, the app stayed
        // running-active for the 20 s), so it is asked for again, three times at most, each
        // time written to the run directory.
        for attempt in 1...3 where !waitState(attempt == 1 ? 5 : 10, { $0 != .runningForeground }) {
            if attempt > 1 { note("retry-leaving-\(attempt)", "Settings did not take the front; asked again (app state \(app.state.rawValue))") }
            once("activate Settings") { settings.activate() }
        }
        XCTAssertTrue(waitState(20) { $0 != .runningForeground }, "the app did not leave the front (\(app.state.rawValue))")
        addTeardownBlock { [self] in once("terminate Settings") { settings.terminate() } }
        // Longer than the grace: the expiration handler runs while the app is away.
        pause(40)
        // Done again, Settings is brought to the front first, so the runner sees the app leave and
        // come back once more (what it missed the first time was the coming back).
        once("activate", again: { settings.activate(); app = XCUIApplication() }) { app.activate() }
        XCTAssertTrue(waitState(20) { $0 == .runningForeground }, "the app did not come back to the front (\(app.state.rawValue))")
        XCTAssertTrue(waitValue("debug.follow", contains: "following"), "the app does not follow its hubs after coming back")
        XCTAssertTrue((element("debug.follow").value as? String)?.hasSuffix(process) == true, "the app was ended while it was away")
        let line = deckLine()
        focus(line, "line")
        line.typeText("echo back")
        element("send").tap()
        XCTAssertTrue(waitValue("pane.content", contains: "echo back"))
        shot("back-after-grace")
    }

    /// The app's state asked once a second until `ok` holds: a predicate expectation on `state`
    /// timed out on the folded Duo after the home button (2026-12-08).
    private func waitState(_ seconds: Int, _ ok: (XCUIApplication.State) -> Bool) -> Bool {
        for _ in 0..<seconds {
            if ok(app.state) { return true }
            pause(1)
        }
        return ok(app.state)
    }

    // MARK: against a throwaway hub

    /// The run's throwaway hub and its token, from the runner's environment. Skipped where the
    /// run has none, and where it has one that cannot be reached now: the hub is on another
    /// machine, behind a forwarded loopback port, and a link that is down is not the app's
    /// failure. The skip says which, and the run's log says when the forward dropped.
    private func throwawayHub() throws -> (String, String) {
        let env = ProcessInfo.processInfo.environment
        guard let hub = env["MUXWAY_HUB"], let token = env["MUXWAY_TOKEN"], !hub.isEmpty, !token.isEmpty else {
            throw XCTSkip("no throwaway hub in reach of this run")
        }
        if let url = URLComponents(string: hub), url.host == "127.0.0.1", let port = url.port, !listens(port: port) {
            throw XCTSkip("not run: no link to the hub (nothing listens on the forwarded port)")
        }
        return (hub, token)
    }

    /// Whether anything accepts a connection on a loopback port: a plain socket, so nothing of
    /// the hub is asked and no token is sent.
    private func listens(port: Int) -> Bool {
        guard (1...65535).contains(port) else { return false }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
        }
    }

    func testReadingAndTypingAgainstTheThrowawayHub() throws {
        let (hub, token) = try throwawayHub()
        launch(["-uitestHub", hub, "-uitestToken", token])
        wait("pane.alice-laptop/work/0.0", 30).tap()
        _ = wait("pane.content")
        shot("hub-pane")
        let line = deckLine()
        focus(line, "line")
        let word = "muxway-ui-\(Int.random(in: 1000...9999))"
        line.typeText("echo \(word)")
        element("send").tap()
        XCTAssertTrue(waitValue("pane.content", contains: word, 30))
        shot("hub-typed")
    }

    /// A drag on the body of a pane whose program has the mouse turns its wheel (issue #12): the
    /// throwaway hub's `x-wheel` pane runs `cat -v` with mouse reporting on, so the notches the
    /// hub typed show on its screen. Down shows older text (`wheelup`, `^[[<64;…M`), up the other
    /// way (`wheeldown`, 65). The pane is every configuration's and every attempt's, one after
    /// another, so the test first asks it for a screen of its own (issue #19): ^C starts the
    /// pane's program over, cleared, under `wheel here` and the next number.
    func testADragOnAPaneWithTheMouseTurnsItsWheelAgainstTheThrowawayHub() throws {
        let (hub, token) = try throwawayHub()
        launch(["-uitestHub", hub, "-uitestToken", token])
        wait("pane.alice-laptop/x-wheel/0.0", 30).tap()
        let body = wait("pane.content")
        func text() -> String { body.value as? String ?? "" }
        // The screen's number, nil when another run's notches scrolled it away.
        func number() -> String? {
            text().components(separatedBy: "\n").last { $0.hasPrefix("wheel here ") }.map { String($0.dropFirst(11)) }
        }
        XCTAssertTrue(waitValue("pane.content", contains: "wheel here", 30) || text().contains("^[[<6"), "the mouse pane did not show: \(text())")
        let before = number()
        openDeck()
        wait("key.C-c").tap()
        var fresh = false
        for _ in 0..<30 where !fresh {
            fresh = number().map { $0 != before } == true && !text().contains("^[[<6")
            if !fresh { pause(1) }
        }
        XCTAssertTrue(fresh, "^C did not start the mouse pane over (it was \(before ?? "scrolled away")): \(text())")
        pause(3) // the tile measures itself and the host sizes the pane
        // In the body's upper part: with the deck out the body's element reaches down under the
        // deck (on the folded Duo three quarters down is the commands' row), and a drag that
        // starts there is the deck's, not the pane's.
        let high = body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
        let low = body.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        high.press(forDuration: 0.1, thenDragTo: low)
        XCTAssertTrue(waitValue("pane.content", contains: "^[[<64;", 30), "a drag down sent no wheelup: \(text())")
        XCTAssertFalse(text().contains("^[[<65;"), "a drag down sent a wheeldown: \(text())")
        shot("wheel-up")
        low.press(forDuration: 0.1, thenDragTo: high)
        XCTAssertTrue(waitValue("pane.content", contains: "^[[<65;", 30), "a drag up sent no wheeldown: \(text())")
        shot("wheel-down")
    }

    /// Two tiles of real panes: one this client sizes, with a frame of box drawing drawn at the
    /// pane's width and then a question with fixed answers; one it may only read, 120 columns
    /// wide with a frame drawn at 110. For the eye (the screenshots) and for two rules: a frame
    /// drawn after the tile sized its pane is as wide as the tile's columns, and the question's
    /// bar leaves the row before it among the rows the tile shows.
    func testTwoTilesAgainstTheThrowawayHub() throws {
        let (hub, token) = try throwawayHub()
        let name = config.isEmpty ? "device" : config
        let mine = "tile.alice-laptop/work/0.0", wide = "tile.alice-laptop/wide/0.0"
        for want in posed ? [true, false] : [landscape] {
            launch(["-uitestHub", hub, "-uitestToken", token, "-screen", "tiles", "-debugRegions", "YES"])
            guard turn(landscape: want) else { continue }
            let a = wait(mine, 40), b = wait(wide, 40)
            let content = a.descendants(matching: .any).matching(identifier: "pane.content").element(boundBy: 0)
            XCTAssertTrue(content.waitForExistence(timeout: 20))
            pause(6) // the tile measures itself and the host sizes the pane
            // The tile's header takes the focus (its body takes a tap only on its rows).
            a.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0)).withOffset(CGVector(dx: 0, dy: 16)).tap()
            let line = deckLine()
            line.tap()
            // A tap that lands while the tile is still being sized is lost: asked once more.
            if (line.value(forKey: "hasKeyboardFocus") as? Bool) != true { pause(2); line.tap() }
            // Where the line stood and whether it took the keyboard, kept with the run: a line
            // that does not take it is the next step's failure, and this says what was on screen.
            let focus = (line.value(forKey: "hasKeyboardFocus") as? Bool) == true
            note("hub-tiles-\(name)-\(shape())-line", "line \(line.frame) hittable \(line.isHittable) focus \(focus); keyboards \(app.keyboards.count) \(app.keyboards.count > 0 ? "\(app.keyboards.element(boundBy: 0).frame)" : ""); window \(app.windows.firstMatch.frame); \(element("debug.regions").value as? String ?? "")")
            if !focus { shot("hub-tiles-\(name)-\(shape())-no-focus") }
            line.typeText("clear; box")
            element("send").tap()
            _ = wait("choice.yes", 30)
            pause(3)
            let text = content.value as? String ?? ""
            let said = element("debug.regions").value as? String ?? ""
            note("hub-tiles-\(name)-\(shape())", "\(said)\ntiles on screen \(a.frame) \(b.frame); content \(content.frame); choice \(element("choice.yes").frame)\n\(text)")
            shot("hub-tiles-\(name)-\(shape())-question")
            // The frame is whole: its top and bottom rules are each one row, as wide as each other.
            let rows = text.components(separatedBy: "\n")
            let top = rows.first { $0.hasPrefix("┌") }, bottom = rows.first { $0.hasPrefix("└") }
            XCTAssertNotNil(top, "no frame in the tile: \(text)")
            XCTAssertEqual(top?.count, bottom?.count, "the frame's rules differ: \(text)")
            XCTAssertTrue(top?.hasSuffix("┐") == true && bottom?.hasSuffix("┘") == true, "the frame was cut or wrapped: \(text)")
            XCTAssertTrue(text.contains("before asking"), "the row before the question is not among the tile's rows")
            // The bar stands above the text, not over it: of each, the part the tiles' area
            // shows. A tile too short for its header, its question and a row (the part-folded
            // Duo upright with the keyboard up leaves 71 pt) clips its body away, and an element
            // reports its frame as it was laid out, clipped or not: there the body's lay below
            // the area, 144 pt of it, and the bar's reached as far down (issue #19).
            let area = element("debug.regions").frame
            let bar = element("choices").frame.intersection(area), shown = content.frame.intersection(area)
            XCTAssertFalse(bar.isEmpty, "the question's bar is out of sight (\(element("choices").frame) in \(area))")
            if shown.height >= 1 {
                XCTAssertLessThanOrEqual(bar.maxY, shown.minY + 1, "the question's bar lies over the pane's text")
            }
            // The answer is in sight and can be pressed, however narrow the tile.
            XCTAssertTrue(element("choice.yes").isHittable, "the answer is out of sight in a tile \(Int(a.frame.width)) pt wide")
            XCTAssertGreaterThanOrEqual(element("choice.yes").frame.minX, a.frame.minX - 1, "the answer is cut at the tile's edge")
            XCTAssertLessThanOrEqual(element("choice.yes").frame.maxX, a.frame.maxX + 1, "the answer is cut at the tile's edge")
            element("choice.yes").tap()
            let answered = NSPredicate(format: "value CONTAINS %@", "answer: yes")
            XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: answered, object: content)], timeout: 30), .completed, "the answer did not reach the pane")
            shot("hub-tiles-\(name)-\(shape())-answered")
        }
        if posed { turn(landscape: true) }
    }
}
