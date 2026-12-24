import AppIntents
import Foundation
import MuxwayClient
import MuxwayProtocol

// Siri and Shortcuts. Four actions: two that read (what waits, how a pane is), one that opens
// the app on a pane, one that answers a question. They run in the app's own process and use
// its one model, so a token never leaves the Keychain for them and every write passes the
// check every write from outside passes. Nothing is told and nothing is done until the owner
// switches *Siri and Shortcuts may read the panes* on; an answer needs its own switch, the
// device unlocked, room under the limit and a spoken yes.

/// What the actions do, apart from the framework that calls them: a test calls these.
@MainActor
enum Voice {
    /// The app's one model, set when the app starts (also when iOS starts it for an action).
    static var model: AppModel?

    static let noConnection = "muxway cannot reach the hub right now."

    private static var now: Int64 { Int64(Date().timeIntervalSince1970) }

    /// The board names are resolved against: the model's own if it has listed, else the saved
    /// one. No request is made. Empty with Siri off, so no pane name reaches the system.
    static func known() -> Board {
        guard let model, model.siriReads else { return Board.empty }
        let own = Board.parse(model.boardJson())
        return own.rows.isEmpty ? BoardStore.load() : own
    }

    static func entity(_ row: Row) -> PaneEntity {
        let name = Speech.plain(row.name, max: Speech.maxName)
        return PaneEntity(id: row.address, name: name.isEmpty ? "A pane" : name, word: row.word ?? "quiet", spoken: Asked.spoken(row.name))
    }

    static func waiting() async -> String {
        guard let model, model.siriReads else { return Asked.off }
        let asked = await model.askedBoard(saved: BoardStore.load())
        return Asked.waiting(asked.board, now: now, fresh: asked.fresh, connected: asked.fresh || BoardStore.connected, withText: model.siriText)
    }

    static func status(_ key: String) async -> String {
        guard let model, model.siriReads else { return Asked.off }
        guard Keys.valid(key) else { return Asked.noPane }
        let asked = await model.askedBoard(saved: BoardStore.load())
        guard let row = asked.board.rows.first(where: { $0.address == key }) else { return Asked.noPane }
        return Asked.pane(row, in: asked.board, now: now, fresh: asked.fresh, withText: model.siriText)
    }

    /// Opens the pane in the app; the words to say when it cannot.
    static func open(_ key: String) -> String? {
        guard let model, model.siriReads else { return Asked.off }
        guard Keys.valid(key), var link = URLComponents(string: "muxway://open") else { return Asked.noPane }
        link.queryItems = [URLQueryItem(name: "pane", value: key)]
        guard let url = link.url else { return Asked.noPane }
        _ = model.openLink(url.absoluteString)
        return nil
    }

    enum Before: Equatable {
        /// Nothing is asked and nothing is sent; the words say why.
        case refused(String)
        /// Ask this aloud; on a yes, send `choice` to the pane `key`.
        case ask(String, key: String, choice: String)
    }

    /// Everything that is checked before the owner is even asked to confirm a voice answer.
    static func before(_ key: String, said: String) async -> Before {
        guard let model else { return .refused(Asked.off) }
        if let why = model.voiceRefusal() { return .refused(why) }
        guard Keys.valid(key) else { return .refused(Outside.gone) }
        let asked = await model.askedBoard(saved: Board.empty)
        guard asked.fresh else { return .refused(noConnection) }
        // The order of the check the write itself passes: listed, then writable, then asking.
        guard let pane = model.pane(key), asked.board.rows.contains(where: { $0.address == key }) else { return .refused(Outside.gone) }
        guard pane.writable else { return .refused(Outside.Refusal.readOnly.words) }
        guard let row = asked.board.rows.first(where: { $0.address == key }), row.state == Board.waiting, row.kind == "question" else {
            return .refused(Outside.gone)
        }
        guard let choice = Asked.choice(said, of: row.choices) else {
            return .refused("That is not one of the answers. " + Speech.line(row, withText: false))
        }
        return .ask(Asked.confirm(row, choice: choice), key: key, choice: choice)
    }

    static func answer(_ key: String, choice: String) async -> String {
        guard let model else { return Asked.off }
        return await model.answerByVoice(key, choice: choice)
    }

    /// The answers a pane's question offers, for Siri to ask with; none unless it is asking now.
    static func choices(_ key: String?) -> [String] {
        guard let key, let row = known().rows.first(where: { $0.address == key }), row.kind == "question" else { return [] }
        return Input.choices(row.choices)
    }
}

/// A pane, as Siri and Shortcuts know it: its key, and its name in plain words.
struct PaneEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Pane")
    static let defaultQuery = PaneQuery()

    let id: String
    let name: String
    let word: String
    /// The other ways the name is said ("web api two" for `web-api-2`), for Siri to listen for.
    let spoken: [String]

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(word)", synonyms: spoken.map { said -> LocalizedStringResource in "\(said)" })
    }
}

/// Resolves a pane from the board the phone holds. It makes no request.
struct PaneQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [PaneEntity] {
        let board = Voice.known()
        return identifiers.filter(Keys.valid).compactMap { id in board.rows.first { $0.address == id } }.map(Voice.entity)
    }

    @MainActor
    func entities(matching string: String) async throws -> [PaneEntity] {
        Asked.rows(string, in: Voice.known()).map(Voice.entity)
    }

    @MainActor
    func suggestedEntities() async throws -> [PaneEntity] {
        Voice.known().rows.prefix(Board.maxRows).map(Voice.entity)
    }
}

struct WhatsWaitingIntent: AppIntent {
    static let title: LocalizedStringResource = "What's waiting"
    static let description = IntentDescription("Says which of your panes wait for you.")
    static let openAppWhenRun = false
    /// A read: allowed on a locked phone, where it is answered from the saved board with its age.
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let said = await Voice.waiting()
        return .result(dialog: IntentDialog(stringLiteral: said))
    }
}

struct PaneStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Pane status"
    static let description = IntentDescription("Says what one pane is doing, and a question it asks.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    /// Asked for when the phrase named no pane ("Pane status in my sessions").
    @Parameter(title: "Pane", requestValueDialog: "Which pane?")
    var pane: PaneEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let said = await Voice.status(pane.id)
        return .result(dialog: IntentDialog(stringLiteral: said))
    }
}

struct OpenPaneIntent: AppIntent {
    static let title: LocalizedStringResource = "Open pane"
    static let description = IntentDescription("Opens muxway on one pane.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Pane")
    var pane: PaneEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        if let why = Voice.open(pane.id) { return .result(dialog: IntentDialog(stringLiteral: why)) }
        return .result(dialog: IntentDialog(stringLiteral: "Opening \(pane.name)."))
    }
}

/// The answers of the pane picked in the same action.
struct ChoiceOptions: DynamicOptionsProvider {
    @IntentParameterDependency<AnswerPaneIntent>(\.$pane) var picked

    @MainActor
    func results() async throws -> [String] {
        Voice.choices(picked?.pane.id)
    }
}

struct AnswerPaneIntent: AppIntent {
    static let title: LocalizedStringResource = "Answer a pane"
    static let description = IntentDescription("Answers a pane's question with one of the answers it offers, after asking you.")
    static let openAppWhenRun = false
    /// A write: never on a locked phone.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Pane")
    var pane: PaneEntity

    @Parameter(title: "Answer", optionsProvider: ChoiceOptions())
    var choice: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        switch await Voice.before(pane.id, said: choice) {
        case .refused(let why):
            return .result(dialog: IntentDialog(stringLiteral: why))
        case .ask(let question, let key, let listed):
            // Throws when the owner says no or says nothing: then nothing is sent.
            try await requestConfirmation(actionName: .send, dialog: IntentDialog(stringLiteral: question))
            let said = await Voice.answer(key, choice: listed)
            return .result(dialog: IntentDialog(stringLiteral: said))
        }
    }
}

/// The phrases Siri takes without any setting up. Each names the app, as the system demands:
/// by its own name or by one of the names `project.yml` declares for it. "muxway" and "Mux" are
/// not heard as an app, so one of those names is the plain word *Sessions*, and the phrases
/// "… my \(.applicationName)" are the ones meant to be said: "How are my sessions going". A
/// phrase may carry one parameter, so an answer is asked for after the pane.
struct MuxwayShortcuts: AppShortcutsProvider {
    /// The phrases below that carry a pane. The system counts each once for every pane it is
    /// told of and stops at `maxPhrases`: a test holds the product under it.
    static let withPane = 9
    static let maxPhrases = 1000

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: WhatsWaitingIntent(),
            phrases: [
                "How are my \(.applicationName) going", "How are my \(.applicationName) doing", "How are my \(.applicationName)",
                "Check my \(.applicationName)", "What's waiting in my \(.applicationName)",
                "Ask \(.applicationName) what's waiting", "What's waiting in \(.applicationName)", "What waits in \(.applicationName)",
            ],
            shortTitle: "What's waiting", systemImageName: "questionmark.square")
        AppShortcut(
            intent: PaneStatusIntent(),
            phrases: [
                "How is \(\.$pane) in my \(.applicationName)", "Check \(\.$pane) in my \(.applicationName)",
                "Status of \(\.$pane) in my \(.applicationName)", "Pane status in my \(.applicationName)",
                "Ask \(.applicationName) how \(\.$pane) is", "Ask \(.applicationName) about \(\.$pane)",
            ],
            shortTitle: "Pane status", systemImageName: "terminal")
        AppShortcut(
            intent: OpenPaneIntent(),
            phrases: ["Open \(\.$pane) in my \(.applicationName)", "Open \(\.$pane) in \(.applicationName)"],
            shortTitle: "Open pane", systemImageName: "rectangle.portrait.and.arrow.forward")
        AppShortcut(
            intent: AnswerPaneIntent(),
            phrases: [
                "Answer \(\.$pane) in my \(.applicationName)", "Answer \(\.$pane) in \(.applicationName)",
                "Answer a question in \(.applicationName)",
            ],
            shortTitle: "Answer a pane", systemImageName: "checkmark.square")
    }
}
