import XCTest
@testable import MuxwayProtocol

final class NamesTests: XCTestCase {
    private let index = Names.index([
        Entry(name: "docs", kind: "dir"), Entry(name: "plans", kind: "dir"), Entry(name: "a b", kind: "dir"), Entry(name: "notes.md", kind: "file"),
        Entry(name: "it's.txt", kind: "file"), Entry(name: "Makefile", kind: "file"), Entry(name: "sock", kind: "other"), Entry(name: ".", kind: "dir"), Entry(name: "..", kind: "dir"),
    ])

    /// What the row shows between a mark's start and end, the name, and the kind.
    private func names(_ line: String) -> [[String]] {
        let s = Array(line.unicodeScalars)
        return Names.find(line, index: index).map { [String(String.UnicodeScalarView(s[$0.start..<$0.end])), $0.name, $0.kind] }
    }

    private func n(_ name: String, _ kind: String) -> [String] { [name, name, kind] }

    func testFindsTheNamesOfAListingInColumnsAndOnePerRow() {
        XCTAssertEqual(names("docs  notes.md  plans  sock"), [n("docs", "dir"), n("notes.md", "file"), n("plans", "dir")])
        XCTAssertEqual(names("plans"), [n("plans", "dir")])
    }

    func testReadsLsLongLsFAndTheQuotingOfLs() {
        XCTAssertEqual(names("drwxr-xr-x 2 alice alice 4096 Nov  2 10:00 docs"), [n("docs", "dir")])
        XCTAssertEqual(names("docs/  notes.md  Makefile*"), [n("docs", "dir"), n("notes.md", "file"), n("Makefile", "file")])
        XCTAssertEqual(names("'a b'  \"it's.txt\"  docs"), [n("a b", "dir"), n("it's.txt", "file"), n("docs", "dir")])
    }

    func testReadsATreeAGitStatusAndProse() {
        XCTAssertEqual(names("├── docs"), [n("docs", "dir")])
        XCTAssertEqual(names("│   └── notes.md"), [n("notes.md", "file")])
        XCTAssertEqual(names("\tmodified:   notes.md"), [n("notes.md", "file")])
        XCTAssertEqual(names("see notes.md, then docs."), [n("notes.md", "file"), n("docs", "dir")])
        XCTAssertEqual(names("(docs) [plans] <notes.md>"), [n("docs", "dir"), n("plans", "dir"), n("notes.md", "file")])
    }

    func testLeavesANameGluedToOtherCharactersAPartOfAPathAndTheDots() {
        XCTAssertEqual(names("mydocs docsy docs/plans notes.md.bak x.docs"), [])
        XCTAssertEqual(names(". .. ./docs ../plans"), [])
        XCTAssertEqual(names("http://example.com/docs"), [])
    }

    func testNeverLinksWhatTheHostDidNotListNorAnEntryOfAnotherKind() {
        XCTAssertEqual(names("sock other things"), [])
        XCTAssertEqual(Names.find("docs", index: Names.index([])), [])
        XCTAssertEqual(Names.find("docs", index: Names.Index.empty), [])
    }

    func testLetsNoTwoNamesOverlap() {
        let idx = Names.index([Entry(name: "a b", kind: "dir"), Entry(name: "b", kind: "file"), Entry(name: "a", kind: "file")])
        XCTAssertEqual(Names.find("a b", index: idx), [Names.Mark(start: 0, end: 3, name: "a b", kind: "dir")])
        XCTAssertEqual(Names.find("b a", index: idx), [Names.Mark(start: 0, end: 1, name: "b", kind: "file"), Names.Mark(start: 2, end: 3, name: "a", kind: "file")])
    }

    func testTheNameAtAColumn() {
        XCTAssertEqual(Names.at("docs  notes.md", col: 7, index: index)?.name, "notes.md")
        XCTAssertNil(Names.at("docs  notes.md", col: 4, index: index))
    }

    func testQuotesEveryNameWhole() {
        XCTAssertEqual(Names.shellQuote("docs"), "'docs'")
        XCTAssertEqual(Names.shellQuote("a b"), "'a b'")
        XCTAssertEqual(Names.shellQuote("it's"), "'it'\\''s'")
        XCTAssertEqual(Names.shellQuote("'; rm -rf ~ #"), "''\\''; rm -rf ~ #'")
        XCTAssertEqual(Names.shellQuote("-n"), "'-n'")
        XCTAssertEqual(Names.shellQuote("$(x)`y`"), "'$(x)`y`'")
    }

    /// Not in the Kotlin suite, where a string is its code units: a quote with a combining mark
    /// after it is one character to Swift, and is still a quote to the shell.
    func testQuotesAQuoteThatCarriesACombiningMark() {
        let quoted = Names.shellQuote("a'\u{301}; id #")
        XCTAssertEqual(Array(quoted.unicodeScalars), Array("'a'\\''".unicodeScalars) + ["\u{301}"] + Array("; id #'".unicodeScalars))
        let line = Names.lineFor("file", name: "x", mode: .command, command: "vim {}\u{301}")
        XCTAssertEqual(line.map { Array($0.unicodeScalars) }, Array("vim 'x'".unicodeScalars) + ["\u{301}"])
    }

    func testTypesCdForADirectoryAndTheSettingForAFile() {
        XCTAssertEqual(Names.lineFor("dir", name: "-x", mode: .preview, command: ""), "cd -- '-x'")
        XCTAssertEqual(Names.lineFor("dir", name: "a b", mode: .cat, command: ""), "cd -- 'a b'")
        XCTAssertNil(Names.lineFor("file", name: "notes.md", mode: .preview, command: ""))
        XCTAssertEqual(Names.lineFor("file", name: "notes.md", mode: .cat, command: ""), "cat -- 'notes.md'")
        XCTAssertEqual(Names.lineFor("file", name: "it's", mode: .command, command: "vim {}"), "vim 'it'\\''s'")
        XCTAssertEqual(Names.lineFor("file", name: "notes.md", mode: .command, command: "less"), "less 'notes.md'")
        XCTAssertNil(Names.lineFor("file", name: "notes.md", mode: .command, command: "  "))
        XCTAssertEqual(Names.lineFor("file", name: "x", mode: .command, command: "diff {} {}"), "diff 'x' 'x'")
    }

    func testTitlesSayWhatATapDoes() {
        XCTAssertEqual(Names.titleFor("dir", name: "docs", mode: .cat, command: ""), "cd docs")
        XCTAssertEqual(Names.titleFor("file", name: "notes.md", mode: .preview, command: ""), "preview notes.md")
        XCTAssertEqual(Names.titleFor("file", name: "notes.md", mode: .cat, command: ""), "cat notes.md")
        XCTAssertEqual(Names.titleFor("file", name: "notes.md", mode: .command, command: "vim {}"), "vim notes.md")
        XCTAssertEqual(Names.titleFor("file", name: "notes.md", mode: .command, command: ""), "preview notes.md")
    }
}
