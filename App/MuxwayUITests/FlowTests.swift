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
            let list = wait(shell).frame, window = app.windows.firstMatch.frame
            // What the layout was given and what it answered, kept with the run.
            let said = wait("debug.regions").value as? String ?? ""
            note("layout-\(config)-\(shape())", "\(said); tile frames on screen \(a) \(b); list row \(list); window \(window)")
            XCTAssertFalse(a.intersects(b.insetBy(dx: 2, dy: 2)), "\(shape()): the tiles overlap")
            XCTAssertEqual(a.minY, b.minY, accuracy: 4, "\(shape()): a row of two")
            // Neither tile under the list, neither off the screen, neither a sliver.
            for (name, tile) in [("first", a), ("second", b)] {
                XCTAssertGreaterThanOrEqual(tile.minX, list.maxX - 1, "\(shape()): the \(name) tile lies under the list (\(said))")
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
    /// active inside the tiles' own view, that region too. As the app is laid out no pose puts an
    /// active division inside the tiles' view: on its side the list ends at the fold and the
    /// pane view begins after it; seated, the tiles end above it and the deck stands below. The
    /// note of each orientation says what was reported.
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
        var screens = [("list", "amber"), ("pane", "amber"), ("tiles", "amber"), ("inbox", "amber"), ("mail", "amber"), ("settings", "amber")]
        if open { screens += [("list", "green"), ("pane", "green"), ("list", "paper"), ("pane", "paper")] }
        var seen: [String] = []
        launch()
        for want in [true, false] {
            guard turn(landscape: want) else { continue }
            seen.append(shape())
            for (screen, theme) in screens {
                launch(["-fixture", "demo", "-screen", screen, "-theme", theme])
                _ = wait("bar.Panes")
                pause(3)
                XCTAssertEqual(landscape, want, "the orientation did not hold over a launch")
                shot("\(config)-\(shape())-\(screen)-\(theme)")
            }
        }
        note("orientations-screens", "orientations seen: \(seen.joined(separator: ", "))")
        turn(landscape: true)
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

    /// Two tiles of real panes: one this client sizes, with a frame of box drawing drawn at the
    /// pane's width and then a question with fixed answers; one it may only read, 120 columns
    /// wide with a frame drawn at 110. For the eye (the screenshots) and for two rules: a frame
    /// drawn after the tile sized its pane is as wide as the tile's columns, and the question's
    /// bar leaves the row before it among the rows the tile shows.
    func testTwoTilesAgainstTheThrowawayHub() throws {
        let env = ProcessInfo.processInfo.environment
        guard let hub = env["MUXWAY_HUB"], let token = env["MUXWAY_TOKEN"], !hub.isEmpty, !token.isEmpty else {
            throw XCTSkip("no throwaway hub in reach of this run")
        }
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
            let line = wait("line")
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
            // The bar stands above the text, not over it.
            XCTAssertLessThanOrEqual(element("choices").frame.maxY, content.frame.minY + 1, "the question's bar lies over the pane's text")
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
