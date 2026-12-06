import XCTest
@testable import MuxwayProtocol

final class SuggestTests: XCTestCase {
    private typealias Body = Suggest.Body

    private let pool = ["git status", "git log --oneline -20", "echo one two", "make test"]
    private let names = Names.index([Entry(name: "docs", kind: "dir"), Entry(name: "notes.md", kind: "file"), Entry(name: "a b", kind: "dir")])

    func testTheShadowFollowsTextBackspaceAndSpaceAndStartsAfreshOnEnterAndTheClearingKeys() {
        var s: String? = ""
        s = Suggest.nextShadow(s, b: Body.text("git st"))
        XCTAssertEqual(s, "git st")
        s = Suggest.nextShadow(s, b: Body.key("BSpace"))
        XCTAssertEqual(s, "git s")
        s = Suggest.nextShadow(s, b: Body.key("BSpace", count: 10))
        XCTAssertEqual(s, "")
        s = Suggest.nextShadow(s, b: Body.text("ls"))
        s = Suggest.nextShadow(s, b: Body.key("Space"))
        XCTAssertEqual(s, "ls ")
        s = Suggest.nextShadow(s, b: Body.key("C-l"))
        XCTAssertEqual(s, "ls ")
        for k in ["Enter", "C-c", "C-u"] { XCTAssertEqual(Suggest.nextShadow("abc", b: Body.key(k)), "") }
    }

    func testTheShadowIsUnknownAfterAKeyItCannotFollowAndKnownAgainAfterEnter() {
        for k in ["Up", "Down", "Tab", "C-r", "Left", "Right", "Home", "End", "Delete", "C-a"] { XCTAssertNil(Suggest.nextShadow("git", b: Body.key(k)), k) }
        XCTAssertNil(Suggest.nextShadow(nil, b: Body.text("x")))
        XCTAssertNil(Suggest.nextShadow(nil, b: Body.key("BSpace")))
        XCTAssertEqual(Suggest.nextShadow(nil, b: Body.key("Enter")), "")
        XCTAssertNil(Suggest.nextShadow("x", b: Body.text("a\nb")))
    }

    func testTheScreensCommandsComeNewestFirstOnceEachWithoutTheCursorRowAChoiceOrASecret() {
        let rows = [
            "alice@box:~/work$ git status", "On branch main", "$ make test", "ok", "❯ ls -la", "$ make test", "❯ 1. Yes", "$ ",
        ]
        XCTAssertEqual(Suggest.screenCommands(rows, skip: 7), ["make test", "ls -la", "git status"])
        XCTAssertEqual(Suggest.screenCommands(["a > b"]), ["b"])
        XCTAssertEqual(Suggest.screenCommands([String(repeating: "x", count: 100) + "$ hidden"]), [])
        XCTAssertEqual(Suggest.screenCommands(["$ mysql -u root -p hunter2", "$ curl -u a:b https://x/", "$ export TOKEN=abc"]), [])
    }

    func testGoesOnFromTheShadowWhereTheRowConfirmsIt() {
        XCTAssertEqual(Suggest.suggest("$ git st", cursorX: 9, shadow: "git st", pool: pool), "atus")
        XCTAssertEqual(Suggest.suggest("alice@box:~$ git st", cursorX: 20, shadow: "git st", pool: pool), "atus")
        XCTAssertNil(Suggest.suggest("$ git status", cursorX: 13, shadow: "git status", pool: pool))
        XCTAssertNil(Suggest.suggest("$ ", cursorX: 3, shadow: "", pool: pool))
        // The screen has not caught up, or shows something else.
        XCTAssertNil(Suggest.suggest("$ git s", cursorX: 8, shadow: "git st", pool: pool))
        XCTAssertNil(Suggest.suggest("$ make", cursorX: 7, shadow: "git st", pool: pool))
    }

    func testWithoutAShadowTakesTheLongestWordBoundarySuffixALineStartsWith() {
        XCTAssertEqual(Suggest.suggest("alice@box:~/work$ git st", cursorX: 25, shadow: nil, pool: pool), "atus")
        XCTAssertEqual(Suggest.suggest("$ echo o", cursorX: 9, shadow: nil, pool: pool), "ne two")
        XCTAssertNil(Suggest.suggest("$ g", cursorX: 4, shadow: nil, pool: pool))
        XCTAssertNil(Suggest.suggest("$ xgit st", cursorX: 10, shadow: nil, pool: pool))
        XCTAssertNil(Suggest.suggest("$ agit", cursorX: 7, shadow: nil, pool: pool))
    }

    func testShowsNothingWithTextRightOfTheCursorAndNothingOffTheRow() {
        XCTAssertNil(Suggest.suggest("$ git st", cursorX: 3, shadow: "git st", pool: pool))
        XCTAssertNil(Suggest.suggest("$ git status", cursorX: 5, shadow: nil, pool: pool))
        XCTAssertEqual(Suggest.suggest("$ git st   ", cursorX: 9, shadow: "git st", pool: pool), "atus")
        XCTAssertEqual(Suggest.suggest("$ echo one", cursorX: 12, shadow: "echo one ", pool: pool), "two")
        XCTAssertEqual(Suggest.suggest("$ echo one", cursorX: 12, shadow: nil, pool: pool), "two")
        XCTAssertNil(Suggest.suggest("$ git st", cursorX: 0, shadow: "git st", pool: pool))
    }

    func testCompletesANameOfTheDirectoryAfterAWordADirectoryWithItsSlash() {
        XCTAssertEqual(Suggest.suggest("$ cd do", cursorX: 8, shadow: "cd do", pool: pool, names: names), "cs/")
        XCTAssertEqual(Suggest.suggest("$ cat no", cursorX: 9, shadow: "cat no", pool: pool, names: names), "tes.md")
        XCTAssertNil(Suggest.suggest("$ cat a", cursorX: 8, shadow: "cat a", pool: pool, names: names))
        XCTAssertEqual(Suggest.suggest("$ cd d", cursorX: 7, shadow: "cd d", pool: pool, names: names), "ocs/")
        XCTAssertNil(Suggest.suggest("$ echo d", cursorX: 9, shadow: "echo d", pool: pool, names: names))
        XCTAssertEqual(Suggest.suggest("$ echo do", cursorX: 10, shadow: "echo do", pool: pool, names: names), "cs/")
        XCTAssertNil(Suggest.suggest("$ do", cursorX: 5, shadow: "do", pool: pool, names: names))
        XCTAssertNil(Suggest.suggest("$ cd docs", cursorX: 10, shadow: "cd docs", pool: pool, names: names))
        XCTAssertEqual(Suggest.suggest("$ git st", cursorX: 9, shadow: "git st", pool: pool, names: names), "atus")
    }

    func testTheLinesGhostIsTheCompletionOfTheTypedText() {
        XCTAssertEqual(Suggest.completion("git st", pool: pool), "atus")
        XCTAssertEqual(Suggest.completion("cd do", pool: pool, names: names), "cs/")
        XCTAssertNil(Suggest.completion("", pool: pool))
        XCTAssertNil(Suggest.completion("git status", pool: pool))
    }

    func testTheFirstWordIsTheGhostUpToAndIncludingTheNextBlank() {
        XCTAssertEqual(Suggest.firstWord("ne two"), "ne ")
        XCTAssertEqual(Suggest.firstWord(" two three"), " two ")
        XCTAssertEqual(Suggest.firstWord("atus"), "atus")
        XCTAssertEqual(Suggest.firstWord(""), "")
    }
}
