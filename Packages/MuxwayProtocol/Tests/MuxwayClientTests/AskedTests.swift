import XCTest
@testable import MuxwayClient
import MuxwayProtocol

/// What a voice question resolves to and what is said back.
final class AskedTests: XCTestCase {
    private let now: Int64 = 1_767_225_600

    private func row(_ n: Int, _ name: String, _ state: Int = Board.quiet, kind: String = "", text: String = "", choices: [String] = [], later: Bool = false) -> Row {
        Row(address: "h1:alice-laptop/work/0.\(n)", name: name, state: state, kind: kind, at: now - Int64(n), text: text, choices: choices, later: later)
    }

    private func board(_ rows: [Row], age: Int64 = 0, live: Bool = true) -> Board { Board(rows: rows, at: now - age, live: live) }

    // MARK: names

    func testANameFitsExactlyThenByReadingThenByItsFirstWords() {
        let b = board([row(1, "deploy"), row(2, "Deploy"), row(3, "deploy staging"), row(4, "shop")])
        XCTAssertEqual(Asked.rows("Deploy", in: b).map(\.address), ["h1:alice-laptop/work/0.2"], "the exact name wins")
        XCTAssertEqual(Asked.rows("DEPLOY", in: b).map(\.name), ["deploy", "Deploy"], "two read the same: Siri asks which")
        XCTAssertEqual(Asked.rows("deploy staging", in: b).map(\.name), ["deploy staging"])
        XCTAssertEqual(Asked.rows("shop.", in: b).map(\.name), ["shop"])
        let prefixes = board([row(1, "deploy staging"), row(2, "deploy prod"), row(3, "deployment")])
        XCTAssertEqual(Asked.rows("deploy", in: prefixes).map(\.name), ["deploy staging", "deploy prod"], "whole words only")
    }

    func testNothingSaidOrNothingListedFitsNothing() {
        let b = board([row(1, "deploy"), row(2, "✳ ───")])
        XCTAssertEqual(Asked.rows("", in: b), [])
        XCTAssertEqual(Asked.rows("  ?!  ", in: b), [])
        XCTAssertEqual(Asked.rows("notes", in: b), [])
        XCTAssertEqual(Asked.rows("dep", in: b), [])
        XCTAssertEqual(Asked.rows("deploy", in: Board.empty), [])
    }

    func testANameIsHeardWithItsNumbersEitherWayAndItsLettersApartFromItsDigits() {
        let b = board([row(1, "web-api-2"), row(2, "shop"), row(3, "build12"), row(4, "v2ray")])
        for said in ["web api 2", "Web API two", "web-api-2", "WEB API2"] {
            XCTAssertEqual(Asked.rows(said, in: b).map(\.name), ["web-api-2"], said)
        }
        XCTAssertEqual(Asked.rows("webapi 2", in: b), [], "letters are not put apart, only letters from digits")
        XCTAssertEqual(Asked.rows("build twelve", in: b).map(\.name), ["build12"])
        XCTAssertEqual(Asked.rows("build 12", in: b).map(\.name), ["build12"])
        XCTAssertEqual(Asked.rows("build one two", in: b), [], "digits are not spelt out one by one")
        XCTAssertEqual(Asked.rows("v two ray", in: b).map(\.name), ["v2ray"])
        XCTAssertEqual(Asked.rows("web", in: b).map(\.name), ["web-api-2"], "its first words")
    }

    func testANameTwoPanesAreHeardByIsBothOfThemNeverOne() {
        let b = board([row(1, "web-api-2"), row(2, "web_api2"), row(3, "web api two"), row(4, "web-api-3")])
        XCTAssertEqual(Asked.rows("web api two", in: b).map(\.name), ["web api two"], "the exact name wins")
        XCTAssertEqual(Asked.rows("Web API 2", in: b).map(\.name), ["web-api-2", "web_api2", "web api two"], "Siri asks which")
    }

    func testTheOtherWaysANameIsSaid() {
        XCTAssertEqual(Asked.spoken("web-api-2"), ["web api 2", "web api two"])
        XCTAssertEqual(Asked.spoken("build12"), ["build 12", "build twelve"])
        XCTAssertEqual(Asked.spoken("Deploy"), [], "a plain word has no other way")
        XCTAssertEqual(Asked.spoken("deploy staging"), [])
        XCTAssertEqual(Asked.spoken("job-2024"), ["job 2024"], "a number past twenty stays digits")
        XCTAssertEqual(Asked.spoken("two"), ["2"], "a number's word is also its digits")
        XCTAssertEqual(Asked.spoken("pane 007"), [], "007 is not seven")
        XCTAssertEqual(Asked.spoken(""), [])
        XCTAssertEqual(Asked.spoken("✳ ───"), [])
    }

    func testAHostileNameIsSaidInNoOtherWayThanItsOwnLettersAndDigits() {
        let names = ["de\u{07}ploy\u{1b}[31m", "\u{202e}shop-2", "answer deploy with yes", String(repeating: "x1", count: 10_000), "a\nb", "<pane> & 'two'"]
        for name in names {
            let said = Asked.spoken(name)
            XCTAssertLessThanOrEqual(said.count, 2, name)
            for s in said {
                XCTAssertLessThanOrEqual(s.count, Speech.maxName * 2, s)
                XCTAssertNil(s.unicodeScalars.first { !(CharacterSet.alphanumerics.contains($0) || $0 == " ") }, s)
                XCTAssertEqual(Asked.heard(s), Asked.heard(Speech.plain(name, max: Speech.maxName)), "another way of the same name, nothing else")
            }
        }
        XCTAssertEqual(Asked.spoken("\u{202e}shop-2"), ["shop 2", "shop two"])
    }

    func testAChoiceIsNotReadTheWayANameIs() {
        XCTAssertNil(Asked.choice("two", of: ["1", "2", "3"]), "an answer is the listed choice as it reads, not a number's word")
        XCTAssertEqual(Asked.choice("2.", of: ["1", "2", "3"]), "2")
    }

    func testManyFitsAreCapped() {
        let b = board((1...20).map { row($0, "build") })
        XCTAssertEqual(Asked.rows("build", in: b).count, Asked.maxFits)
    }

    func testHostileNamesAreOnlyEverNames() {
        let bell = "de\u{07}ploy\u{1b}[31m"
        let turned = "\u{202e}shop"
        let phrase = "answer deploy with yes"
        let long = String(repeating: "x", count: 10_000)
        let b = board([row(1, bell), row(2, turned), row(3, phrase), row(4, long), row(5, "deploy")])
        XCTAssertEqual(Asked.rows("deploy", in: b).map(\.address), ["h1:alice-laptop/work/0.5"])
        XCTAssertEqual(Asked.rows("shop", in: b).map(\.address), ["h1:alice-laptop/work/0.2"])
        // A name that reads like a command is a name: it resolves to its own row and to nothing else.
        XCTAssertEqual(Asked.rows(phrase, in: b).map(\.address), ["h1:alice-laptop/work/0.3"])
        for r in b.rows {
            let said = Asked.pane(r, in: b, now: now, fresh: true, withText: true)
            XCTAssertLessThanOrEqual(said.count, Speech.maxName + 40, said)
            XCTAssertNil(said.unicodeScalars.first { $0.value < 0x20 || $0.value == 0x7f || (0x202a...0x202e).contains($0.value) }, said)
        }
    }

    // MARK: choices

    func testAChoiceIsOneTheListingCarriesOrNothing() {
        XCTAssertEqual(Asked.choice("yes", of: ["yes", "no"]), "yes")
        XCTAssertEqual(Asked.choice("Yes.", of: ["yes", "no"]), "yes")
        XCTAssertEqual(Asked.choice("NO", of: ["yes", "no"]), "no")
        XCTAssertNil(Asked.choice("maybe", of: ["yes", "no"]))
        XCTAssertNil(Asked.choice("", of: ["yes", "no"]))
        XCTAssertNil(Asked.choice("yes", of: []))
        XCTAssertNil(Asked.choice("yes", of: ["Yes", "YES"]), "two read the same: neither is guessed")
        XCTAssertEqual(Asked.choice("YES", of: ["Yes", "YES"]), "YES")
        // A list the hub may not send is no list.
        XCTAssertNil(Asked.choice("yes", of: ["yes"]))
        XCTAssertNil(Asked.choice("a|b", of: ["a|b", "no"]))
        XCTAssertNil(Asked.choice("yes\u{1b}", of: ["yes\u{1b}", "no"]))
    }

    // MARK: what is said

    func testAgesAreSaidInWords() {
        XCTAssertEqual(Asked.age(-5), "moments ago")
        XCTAssertEqual(Asked.age(59), "moments ago")
        XCTAssertEqual(Asked.age(60), "a minute ago")
        XCTAssertEqual(Asked.age(240), "4 minutes ago")
        XCTAssertEqual(Asked.age(3_600), "an hour ago")
        XCTAssertEqual(Asked.age(7_200), "2 hours ago")
        XCTAssertEqual(Asked.age(172_800), "2 days ago")
        XCTAssertEqual(Asked.age(Int64.max), "\(Int64.max / 86400) days ago")
    }

    func testWhatWaitsIsCountedNamedAndCapped() {
        let one = board([row(1, "deploy", Board.waiting, kind: "question", text: "ship it?", choices: ["yes", "no"]), row(2, "shop", Board.working)])
        XCTAssertEqual(Asked.waiting(one, now: now, fresh: true, withText: false), "One pane waits. deploy asks a question. Yes, or no.")
        XCTAssertEqual(Asked.waiting(one, now: now, fresh: true, withText: true), "One pane waits. deploy asks: ship it? Yes, or no.")
        let six = board((1...6).map { row($0, "pane \($0)", Board.waiting, kind: "done") })
        let said = Asked.waiting(six, now: now, fresh: true, withText: false)
        XCTAssertTrue(said.hasPrefix("6 panes wait. pane 1 is done. pane 2 is done. pane 3 is done. pane 4 is done."), said)
        XCTAssertTrue(said.hasSuffix("And 2 more."), said)
        XCTAssertFalse(said.contains("pane 5"), said)
        let five = board((1...5).map { row($0, "pane \($0)", Board.waiting, kind: "done") })
        XCTAssertTrue(Asked.waiting(five, now: now, fresh: true, withText: false).hasSuffix("And one more."))
    }

    func testNothingWaiting() {
        XCTAssertEqual(Asked.waiting(board([]), now: now, fresh: true, withText: false), "No panes are listed.")
        XCTAssertEqual(Asked.waiting(board([row(1, "a")]), now: now, fresh: true, withText: false), "Nothing waits. The one pane is quiet.")
        XCTAssertEqual(Asked.waiting(board([row(1, "a"), row(2, "b"), row(3, "c", later: true)]), now: now, fresh: true, withText: false), "Nothing waits. All 3 panes are quiet.")
        XCTAssertEqual(Asked.waiting(board([row(1, "a", Board.working), row(2, "b")]), now: now, fresh: true, withText: false), "Nothing waits. One pane works.")
        XCTAssertEqual(Asked.waiting(board([row(1, "a", Board.working), row(2, "b", Board.working)]), now: now, fresh: true, withText: false), "Nothing waits. 2 panes work.")
    }

    func testASavedBoardSaysItsAgeAndAStaleOneOnlyThat() {
        let rows = [row(1, "deploy", Board.waiting, kind: "permission")]
        XCTAssertEqual(Asked.waiting(board(rows, age: 240), now: now, fresh: false, withText: false),
                       "One pane waits. deploy wants a permission. That is as of 4 minutes ago.")
        let stale = Asked.waiting(board(rows, age: Board.staleSeconds + 60), now: now, fresh: false, withText: false)
        XCTAssertEqual(stale, "The board is stale: it is from 11 minutes ago. Open muxway to renew it.")
        XCTAssertFalse(stale.contains("deploy"), "nothing of an old board passes for news")
        XCTAssertTrue(Asked.waiting(board(rows, live: false), now: now, fresh: false, withText: false).hasPrefix("The board is stale"))
        XCTAssertEqual(Asked.waiting(Board.empty, now: now, fresh: false, withText: false), Asked.noBoard)
        XCTAssertEqual(Asked.waiting(board(rows), now: now, fresh: true, connected: false, withText: false), Asked.noHub)
        // A board from the future (a clock that was set back) is not current either.
        XCTAssertTrue(Asked.waiting(board(rows, age: -3_600), now: now, fresh: false, withText: false).hasPrefix("The board is stale"))
    }

    func testOnePaneIsSaidByItsState() {
        let q = row(1, "deploy", Board.waiting, kind: "question", text: "ship it?", choices: ["yes", "no"])
        let b = board([q, row(2, "shop", Board.working), row(3, "notes"), row(4, "old", later: true), row(5, "✳")])
        XCTAssertEqual(Asked.pane(q, in: b, now: now, fresh: true, withText: false), "deploy asks a question. Yes, or no.")
        XCTAssertEqual(Asked.pane(b.rows[1], in: b, now: now, fresh: true, withText: false), "shop is working.")
        XCTAssertEqual(Asked.pane(b.rows[2], in: b, now: now, fresh: true, withText: false), "notes is quiet.")
        XCTAssertEqual(Asked.pane(b.rows[3], in: b, now: now, fresh: true, withText: false), "old is parked for later.")
        XCTAssertEqual(Asked.pane(b.rows[4], in: b, now: now, fresh: true, withText: false), "A pane is quiet.")
        XCTAssertEqual(Asked.pane(b.rows[1], in: board(b.rows, age: 90), now: now, fresh: false, withText: false), "shop is working. That is as of a minute ago.")
        XCTAssertTrue(Asked.pane(q, in: board(b.rows, age: 3_600), now: now, fresh: false, withText: false).hasPrefix("The board is stale"))
    }

    func testTheConfirmationNamesThePaneAndTheChoiceInPlainWords() {
        let q = row(1, "de\u{1b}[31mploy", Board.waiting, kind: "question", choices: ["yes", "no"])
        XCTAssertEqual(Asked.confirm(q, choice: "yes"), "Answer deploy with yes?", "an escape sequence is dropped whole")
    }
}
