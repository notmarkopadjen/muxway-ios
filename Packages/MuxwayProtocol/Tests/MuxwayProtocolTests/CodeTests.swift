import XCTest
@testable import MuxwayProtocol

final class CodeTests: XCTestCase {
    private typealias Kind = Code.Kind

    private func run(_ kind: Kind, _ text: String) -> Code.Run { Code.Run(kind: kind, text: text) }
    private func kinds(_ lang: String, _ text: String) -> [Code.Run] { Code.tokenize(lang, text: text) }

    func testALanguageComesFromItsNameOrAFilesExtension() {
        XCTAssertEqual("kt", Code.languageOf("Main.kt"))
        XCTAssertEqual("kt", Code.languageOf("kotlin"))
        XCTAssertEqual("sh", Code.languageOf("bash"))
        XCTAssertEqual("html", Code.languageOf("page.svg"))
        XCTAssertNil(Code.languageOf("notes.txt"))
        XCTAssertNil(Code.languageOf(""))
        XCTAssertEqual("make", Code.languageOf("src/Makefile"))
        XCTAssertEqual("dockerfile", Code.languageOf("Dockerfile"))
        XCTAssertEqual("html", Code.languageOf("Views/Index.cshtml"))
        XCTAssertEqual("hcl", Code.languageOf("main.tf"))
        XCTAssertEqual("ps1", Code.languageOf("run.ps1"))
        XCTAssertEqual("json", Code.languageOf("a.ipynb"))
    }

    func testTheLanguagesAProjectAddsAreKnown() {
        XCTAssertEqual(
            [run(.keyword, "def"), run(.text, " go "), run(.comment, "# run"), run(.text, "\n  puts "), run(.string, "'hi'"), run(.text, "\n"), run(.keyword, "end")],
            kinds("rb", "def go # run\n  puts 'hi'\nend")
        )
        XCTAssertEqual(
            [run(.name, "all"), run(.punct, ":"), run(.text, " "), run(.name, "$(SRC)"), run(.text, "\n\t@echo "), run(.name, "${X}"), run(.text, " "), run(.comment, "# done")],
            kinds("make", "all: $(SRC)\n\t@echo ${X} # done")
        )
        XCTAssertEqual([run(.keyword, "FROM"), run(.text, " alpine\n"), run(.keyword, "RUN"), run(.text, " echo "), run(.name, "$HOME")], kinds("dockerfile", "FROM alpine\nRUN echo $HOME"))
        XCTAssertEqual([run(.comment, "; c"), run(.text, "\n"), run(.name, "key"), run(.text, " "), run(.punct, "="), run(.text, " "), run(.number, "1")], kinds("ini", "; c\nkey = 1"))
        XCTAssertEqual([run(.comment, "' c"), run(.text, "\n"), run(.keyword, "Dim"), run(.text, " s "), run(.punct, "="), run(.text, " "), run(.string, "\"x\"")], kinds("vb", "' c\nDim s = \"x\""))
    }

    func testCommentsStringsNumbersKeywordsAndNamesAreToldApart() {
        XCTAssertEqual(
            [run(.keyword, "val"), run(.text, " x "), run(.punct, "="), run(.text, " "), run(.number, "42"), run(.text, " "), run(.comment, "// hi")],
            kinds("kt", "val x = 42 // hi")
        )
        XCTAssertEqual([run(.keyword, "def"), run(.text, " f"), run(.punct, "():"), run(.text, " "), run(.string, "'a'")], kinds("py", "def f(): 'a'"))
        XCTAssertEqual([run(.comment, "/* a\nb */"), run(.text, " x")], kinds("go", "/* a\nb */ x"))
        // A quoted word before a colon is a key; a shell's $var is a name and its $# is not a comment.
        XCTAssertEqual([run(.name, "\"a\""), run(.punct, ":"), run(.text, " "), run(.string, "\"b\"")], kinds("json", "\"a\": \"b\""))
        XCTAssertEqual([run(.keyword, "if"), run(.text, " "), run(.name, "$x"), run(.text, " "), run(.name, "${y}")], kinds("sh", "if $x ${y}"))
        XCTAssertEqual([run(.punct, "<"), run(.keyword, "a"), run(.text, " "), run(.name, "href"), run(.punct, "="), run(.string, "\"x\""), run(.punct, ">"), run(.text, "hi"), run(.punct, "</"), run(.keyword, "a"), run(.punct, ">")], kinds("html", "<a href=\"x\">hi</a>"))
        XCTAssertEqual([run(.text, "anything goes")], kinds("brainfuck", "anything goes"))
    }

    func testTheRunsCutIntoLines() {
        let lines = Code.lines(Code.tokenize("kt", text: "val a = 1\n// two\n"))
        XCTAssertEqual(3, lines.count)
        XCTAssertEqual([Kind.keyword, .text, .punct, .text, .number], lines[0].map { $0.kind })
        XCTAssertEqual([run(.comment, "// two")], lines[1])
        XCTAssertEqual([], lines[2])
    }
}
