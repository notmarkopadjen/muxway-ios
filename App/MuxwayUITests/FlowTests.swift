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

    private func launch(_ arguments: [String] = ["-fixture", "demo"]) {
        app.launchArguments = arguments
        app.launch()
        if posed {
            // Never folded and called open: the inner display's window is far wider than the outer's.
            let w = app.windows.firstMatch.frame
            XCTAssertGreaterThan(max(w.width, w.height), 800, "\(config): the app is not on the inner display (\(Int(w.width))x\(Int(w.height)))")
        }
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
    //
    // An element is resolved from one snapshot of the app's tree (`element(boundBy:)`), not with
    // `firstMatch`: a first-match query walks the tree an element and an attribute at a time,
    // hundreds of calls into the app's main thread, and on a hosted runner such a walk took up
    // to a minute and timed out ("Timed out while evaluating UI query") where a snapshot of the
    // same tree took a fifth of a second (the run logs of 2026-12-07).
    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).element(boundBy: 0) }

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

    // MARK: iPhone Duo open and part-folded (the duo-open and duo-half configurations; skipped everywhere else)

    /// Asks for an orientation and says whether the screen took it: on iPhone Duo the call is
    /// reported to succeed and change nothing, so the window's own shape is what counts.
    @discardableResult
    private func rotate(_ orientation: UIDeviceOrientation) -> Bool {
        XCUIDevice.shared.orientation = orientation
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(value: false), object: nil)], timeout: 2)
        return landscape == orientation.isLandscape
    }

    private var landscape: Bool {
        let f = app.windows.firstMatch.frame
        return f.width > f.height
    }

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
        for orientation in [UIDeviceOrientation.landscapeRight, .portrait] {
            // An orientation the simulator does not take is not tested, and the name says which one was.
            guard rotate(orientation) else { continue }
            XCTAssertTrue(wait(shell).isHittable, "the list is not beside the pane")
            XCTAssertFalse(element("bar.Back").exists, "regular width has nothing to go back to")
            XCTAssertFalse(element("tab.alice-laptop/work/1.1").exists, "the list is the strip in regular width")
            shot(landscape ? "open-landscape-pane" : "open-portrait-pane")
        }
        rotate(.landscapeRight)
    }

    func testOpenTwoTilesStandSideBySide() throws {
        try XCTSkipUnless(posed, "not an open or part-folded configuration")
        launch(["-fixture", "demo", "-screen", "tiles"])
        let a = wait("tile.alice-laptop/work/1.0").frame, b = wait("tile.alice-laptop/work/1.1").frame
        XCTAssertFalse(a.intersects(b.insetBy(dx: 2, dy: 2)), "the tiles overlap")
        XCTAssertEqual(a.minY, b.minY, accuracy: 4, "a row of two")
        // Equal shares: neither is a sliver beside the other (seen once, on 2026-12-07).
        XCTAssertEqual(a.width, b.width, accuracy: max(a.width, b.width) * 0.25, "one tile is squeezed (\(a) beside \(b))")
        shot(landscape ? "open-landscape-tiles" : "open-portrait-tiles")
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
        for orientation in [UIDeviceOrientation.landscapeRight, .portrait, .landscapeLeft] {
            rotate(orientation)
            check()
        }
        rotate(.portrait)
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
        guard let division = divisions.first else { throw XCTSkip("flat open: no division region is reported (\(said))") }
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

    /// Part-folded: no tile's frame lies in the fold as the system reports it (frames on the
    /// screen: the view's place plus the region's own frame).
    func testHalfNoTileLiesInTheFold() throws {
        try XCTSkipUnless(half, "not the part-folded configuration")
        launch(["-fixture", "demo", "-screen", "tiles", "-debugRegions", "YES"])
        let area = wait("debug.regions")
        let said = area.value as? String ?? ""
        note("regions-half", "\(said); area \(area.frame); window \(app.windows.firstMatch.frame)")
        for division in said.components(separatedBy: "; ") where division.hasPrefix("division ") && division.hasSuffix(" on") {
            let n = division.split(separator: " ")[1].split(separator: ",").compactMap { Double($0) }
            guard n.count == 4 else { continue }
            let fold = CGRect(x: Double(area.frame.minX) + n[0], y: Double(area.frame.minY) + n[1], width: n[2], height: n[3])
            for id in ["tile.alice-laptop/work/1.0", "tile.alice-laptop/work/1.1"] {
                XCTAssertFalse(element(id).frame.intersects(fold.insetBy(dx: 1, dy: 1)), "\(id) lies in the fold \(fold)")
            }
        }
        shot("\(config)-tiles-regions")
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
        let line = wait("line")
        line.tap()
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
        for (screen, theme) in [("list", "amber"), ("pane", "amber"), ("tiles", "amber"), ("inbox", "amber"), ("mail", "amber"), ("settings", "amber"),
                                ("list", "green"), ("pane", "green"), ("list", "paper"), ("pane", "paper")] {
            launch(["-fixture", "demo", "-screen", screen, "-theme", theme])
            _ = wait("bar.Panes")
            _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(value: false), object: nil)], timeout: 3)
            shot("\(config)-\(screen)-\(theme)")
        }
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
