import XCTest
@testable import MuxwayProtocol

final class MarkdownTests: XCTestCase {
    private typealias Block = Markdown.Block
    private typealias Span = Markdown.Span

    func testBlocksOfAPlan() {
        let src = """
            # Plan

            ## Now

            - [x] Journal: append, replay
            - [ ] Compaction
              with a second row

            > a quote

            ```sh
            dotnet test
            ```

            | # | Test |
            |---|------|
            | 1 | Append |

            ---
            The end, in **bold** and `code`.
            """
        let b = Markdown.parse(src)
        XCTAssertEqual(8, b.count)
        guard b.count == 8 else { return }
        XCTAssertEqual(Block.heading(level: 1, text: "Plan"), b[0])
        XCTAssertEqual(Block.heading(level: 2, text: "Now"), b[1])
        XCTAssertEqual(Block.items(ordered: false, items: [[.para(text: "[x] Journal: append, replay")], [.para(text: "[ ] Compaction\nwith a second row")]]), b[2])
        XCTAssertEqual(Block.quote(blocks: [.para(text: "a quote")]), b[3])
        XCTAssertEqual(Block.code(lang: "sh", text: "dotnet test"), b[4])
        XCTAssertEqual(Block.table(head: ["#", "Test"], rows: [["1", "Append"]]), b[5])
        XCTAssertEqual(Block.rule, b[6])
        XCTAssertEqual(Block.para(text: "The end, in **bold** and `code`."), b[7])
    }

    func testIndentedCodeAndOrderedItems() {
        let b = Markdown.parse("1. one\n2. two\n\n# Code\n\n    make test\n    ok\n")
        XCTAssertEqual([
            Block.items(ordered: true, items: [[.para(text: "one")], [.para(text: "two")]]),
            Block.heading(level: 1, text: "Code"),
            Block.code(lang: "", text: "make test\nok"),
        ], Array(b.prefix(3)))
    }

    func testInlineRuns() {
        XCTAssertEqual(
            [Span(text: "in "), Span(text: "bold", bold: true), Span(text: " and "), Span(text: "x", code: true), Span(text: " and "), Span(text: "it", italic: true), Span(text: " "), Span(text: "gone", strike: true)],
            Markdown.inline("in **bold** and `x` and *it* ~~gone~~")
        )
        XCTAssertEqual([Span(text: "see "), Span(text: "the hub", href: "https://hub.example.com"), Span(text: ".")], Markdown.inline("see [the hub](https://hub.example.com)."))
        XCTAssertEqual([Span(text: "see "), Span(text: "the plan"), Span(text: ".")], Markdown.inline("see [the plan](docs/PLAN.md)."))
        let runs = Markdown.inline("**a `b` c**")
        XCTAssertEqual([Span(text: "a `b` c", bold: true)], [Span(text: runs.map { s in s.code ? "`\(s.text)`" : s.text }.joined(), bold: true)])
    }

    func testATagIsText() {
        XCTAssertEqual([Block.para(text: "<script>alert(1)</script> stays text")], Markdown.parse("<script>alert(1)</script> stays text"))
    }
}
