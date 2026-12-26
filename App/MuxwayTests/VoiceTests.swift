import AppIntents
import MuxwayClient
import MuxwayProtocol
import XCTest
@testable import Muxway

/// Siri's actions, called as the framework calls them but without Siri: what is told with the
/// switches off and on, what a pane's name resolves to, and every check a voice answer passes
/// before the owner is asked and before anything is sent. The hub is the app's fixture
/// (synthetic content, no network).
@MainActor
final class VoiceTests: XCTestCase {
    private var hub: FixtureHub!
    private var model: AppModel!
    private var before: AppModel?
    private let claude = "alice-laptop/work/1.0"
    private let readOnly = "build-box/ci/1.0"

    override func setUp() async throws {
        hub = FixtureHub("demo")
        model = AppModel(tokens: MemoryTokens(), store: MemoryStore(), debug: true, model: "iPhone", userAgent: "muxway-ios/test", transport: hub)
        XCTAssertNil(model.saveHub(id: nil, name: "home", url: FixtureHub.url, token: FixtureHub.token))
        before = Voice.model
        Voice.model = model
    }

    override func tearDown() async throws {
        Voice.model = before
    }

    private func siri(read: Bool, answer: Bool) {
        var s = model.settings
        s.siriRead = read
        s.siriAnswer = answer
        model.saveSettings(s)
    }

    private func key(_ address: String) -> String { Keys.make(model.conns[0].id, address) }

    private var answers: Int { hub.seen.filter { $0.hasSuffix("/answer") }.count }

    // MARK: off

    func testWithTheSwitchOffSiriIsToldNothingAndDoesNothing() async throws {
        await model.listAll()
        let requests = hub.seen.count
        XCTAssertEqual(Voice.known(), Board.empty)
        let waiting = await Voice.waiting()
        XCTAssertEqual(waiting, Asked.off)
        let status = await Voice.status(key(claude))
        XCTAssertEqual(status, Asked.off)
        XCTAssertEqual(Voice.open(key(claude)), Asked.off)
        XCTAssertFalse(model.viewOpen)
        let asked = await Voice.before(key(claude), said: "yes")
        XCTAssertEqual(asked, .refused(Asked.off))
        let said = await Voice.answer(key(claude), choice: "yes")
        XCTAssertEqual(said, Asked.off)
        let named = try await PaneQuery().entities(matching: "claude")
        let suggested = try await PaneQuery().suggestedEntities()
        let byId = try await PaneQuery().entities(for: [key(claude)])
        XCTAssertTrue(named.isEmpty && suggested.isEmpty && byId.isEmpty, "no pane name reaches the system")
        XCTAssertEqual(Voice.choices(key(claude)), [])
        XCTAssertEqual(hub.seen.count, requests, "and no request was made for any of it")
    }

    // MARK: the policies

    func testAWriteAndAnOpenNeedTheDeviceUnlockedAndAReadDoesNot() {
        XCTAssertEqual(AnswerPaneIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(OpenPaneIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(WhatsWaitingIntent.authenticationPolicy, .alwaysAllowed)
        XCTAssertEqual(PaneStatusIntent.authenticationPolicy, .alwaysAllowed)
        XCTAssertFalse(AnswerPaneIntent.openAppWhenRun)
        XCTAssertTrue(OpenPaneIntent.openAppWhenRun)
    }

    // MARK: reads

    func testWhatWaitsIsSaidFromAFreshListing() async {
        siri(read: true, answer: false)
        let said = await Voice.waiting()
        XCTAssertTrue(said.hasPrefix("2 panes wait."), said)
        XCTAssertFalse(said.contains("as of"), "a listing made just now has no age: \(said)")
        XCTAssertFalse(said.contains(FixtureHub.token))
        XCTAssertTrue(hub.seen.contains { $0.hasSuffix("/v1/panes") })
    }

    func testAPaneIsSaidByItsKeyAndAnOddKeyIsNoPane() async {
        siri(read: true, answer: false)
        let said = await Voice.status(key(claude))
        XCTAssertTrue(said.contains("asks"), said)
        let unlisted = await Voice.status(Keys.make(model.conns[0].id, "alice-laptop/gone/9.9"))
        XCTAssertEqual(unlisted, Asked.noPane)
        for odd in ["", "not a key", "../../etc/passwd", "alice-laptop/work/1.0\u{1b}[2J", String(repeating: "a", count: 5_000)] {
            let refused = await Voice.status(odd)
            XCTAssertEqual(refused, Asked.noPane, odd)
        }
    }

    func testAPaneResolvesByNameAndOnlyToListedPanes() async throws {
        siri(read: true, answer: false)
        await model.listAll()
        let all = try await PaneQuery().suggestedEntities()
        XCTAssertEqual(all.count, 7)
        XCTAssertTrue(all.allSatisfy { Keys.valid($0.id) })
        let first = try XCTUnwrap(all.first)
        let again = try await PaneQuery().entities(matching: first.name)
        XCTAssertTrue(again.contains { $0.id == first.id })
        let byId = try await PaneQuery().entities(for: [first.id, "not a key", Keys.make(model.conns[0].id, "alice-laptop/gone/9.9")])
        XCTAssertEqual(byId.map(\.id), [first.id])
        for e in all {
            XCTAssertFalse(e.name.isEmpty)
            XCTAssertNil(e.name.unicodeScalars.first { $0.value < 0x20 }, "a name is plain words by the time the system has it")
            XCTAssertFalse(e.name.contains(FixtureHub.token) || e.id.contains(FixtureHub.token))
            // The other ways a name is said are made of the name's own letters and digits, and
            // said back they mean that pane.
            XCTAssertLessThanOrEqual(e.spoken.count, 2)
            for said in e.spoken {
                XCTAssertNil(said.unicodeScalars.first { !(CharacterSet.alphanumerics.contains($0) || $0 == " ") }, said)
                XCTAssertFalse(said.contains(FixtureHub.token))
                let heard = try await PaneQuery().entities(matching: said)
                XCTAssertTrue(heard.contains { $0.id == e.id }, said)
            }
        }
    }

    // MARK: the phrases

    func testTheAppAnswersToAPlainWordAndItsPhrasesStayUnderTheSystemsCount() throws {
        let names = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "INAlternativeAppNames") as? [[String: String]])
        XCTAssertTrue(names.contains { $0["INAlternativeAppName"] == "Sessions" }, "\"How are my sessions going\" names the app by this")
        XCTAssertLessThanOrEqual(names.count, 3, "an app with a fourth name is not installed (TooManyAlternativeAppNames)")
        // Every pane the system is told of is one phrase for each phrase that carries a pane.
        XCTAssertLessThanOrEqual(MuxwayShortcuts.withPane * Board.maxRows, MuxwayShortcuts.maxPhrases)
        XCTAssertLessThanOrEqual(MuxwayShortcuts.appShortcuts.count, 10)
    }

    func testWithTheSwitchOffNoNameAndNoOtherWayOfSayingOneReachesTheSystem() async throws {
        await model.listAll()
        let suggested = try await PaneQuery().suggestedEntities()
        XCTAssertEqual(suggested.count, 0)
        let matched = try await PaneQuery().entities(matching: "claude")
        XCTAssertEqual(matched.count, 0)
    }

    func testOpeningGoesThroughTheLinkEveryLinkGoesThrough() async {
        siri(read: true, answer: false)
        await model.listAll()
        XCTAssertNil(Voice.open(key(claude)))
        XCTAssertEqual(model.view.focused, key(claude))
        XCTAssertEqual(Voice.open("not a key"), Asked.noPane)
    }

    // MARK: the answer

    func testAnAnswerNeedsItsOwnSwitch() async {
        siri(read: true, answer: false)
        let asked = await Voice.before(key(claude), said: "yes")
        XCTAssertEqual(asked, .refused(Asked.answerOff))
        let said = await Voice.answer(key(claude), choice: "yes")
        XCTAssertEqual(said, Asked.answerOff)
        XCTAssertEqual(answers, 0)
    }

    func testOnlyAListedChoiceOfAPaneThatAsksIsEverConfirmed() async throws {
        siri(read: true, answer: true)
        let notOne = await Voice.before(key(claude), said: "maybe")
        guard case .refused(let why) = notOne else { return XCTFail("\(notOne)") }
        XCTAssertTrue(why.hasPrefix("That is not one of the answers."), why)
        try await Task.sleep(nanoseconds: 1_100_000_000)
        let reading = await Voice.before(key(readOnly), said: "yes")
        XCTAssertEqual(reading, .refused("Read only"), "a pane this token may not write is not even asked about")
        try await Task.sleep(nanoseconds: 1_100_000_000)
        let unlisted = await Voice.before(Keys.make(model.conns[0].id, "alice-laptop/gone/9.9"), said: "yes")
        XCTAssertEqual(unlisted, .refused(Outside.gone))
        try await Task.sleep(nanoseconds: 1_100_000_000)
        let odd = await Voice.before("not a key", said: "yes")
        XCTAssertEqual(odd, .refused(Outside.gone))
        XCTAssertEqual(answers, 0, "nothing was sent while nothing was confirmed")
    }

    func testAConfirmedAnswerIsSentOnceAndTheSecondFindsNothing() async throws {
        siri(read: true, answer: true)
        let asked = await Voice.before(key(claude), said: "Yes.")
        guard case .ask(let question, let k, let choice) = asked else { return XCTFail("\(asked)") }
        XCTAssertEqual(choice, "yes", "what is sent is the listed choice, not what was heard")
        XCTAssertTrue(question.hasPrefix("Answer ") && question.hasSuffix(" with yes?"), question)
        XCTAssertEqual(answers, 0, "asking sends nothing")
        let said = await Voice.answer(k, choice: choice)
        XCTAssertEqual(said, "Answered yes")
        XCTAssertEqual(answers, 1)
        let again = await Voice.answer(k, choice: choice)
        XCTAssertEqual(again, Outside.gone)
        XCTAssertEqual(answers, 1)
    }

    func testTwoAnswersInsideASecondAreOneTooMany() async {
        siri(read: true, answer: true)
        _ = await Voice.before(key(claude), said: "yes")
        let second = await Voice.before(key(claude), said: "yes")
        XCTAssertEqual(second, .refused(Asked.tooFast))
    }

    func testAReadOnlyPaneIsRefusedBeforeAnyRequest() async {
        siri(read: true, answer: true)
        let said = await Voice.answer(key(readOnly), choice: "yes")
        XCTAssertEqual(said, "Read only")
        XCTAssertEqual(answers, 0)
    }
}
