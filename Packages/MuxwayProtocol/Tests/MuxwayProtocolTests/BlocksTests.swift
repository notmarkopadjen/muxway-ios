import XCTest
@testable import MuxwayProtocol

final class BlocksTests: XCTestCase {
    private let frame = [
        "❯ Take a note in memory that ADO tickets are links",
        "",
        "● Noted and indexed. The rule is saved as a feedback memory",
        "  and listed at the top of the index.",
        "",
        "  Applied right away:",
        "",
        "  - AB#2174 daily statistics freeze",
        "  - AB#2175 binds page hides outages",
        "",
        "  │ The memory records the link formats",
        "  │ for work items and pull requests.",
        "  │",
        "  │ Apply it in replies.",
        "",
        "  ⎿  Ran 2 shell commands",
        "     wrote 1 memory",
        "",
        "✻ Cooked for 21s · done 5:04 PM",
        "",
        "> quoted",
        "> rows",
        "plain text after",
    ]

    func testFindsBulletsWithTheirRowsBarsResultsAndQuotes() {
        let all = Blocks.find(frame)
        XCTAssertEqual([[0, 0], [2, 8], [10, 13], [15, 16], [18, 18], [20, 21]], all.map { [$0.start, $0.end] })
        guard all.count == 6 else { return }
        XCTAssertEqual("Take a note in memory that ADO tickets are links", all[0].text)
        XCTAssertEqual(
            [
                "Noted and indexed. The rule is saved as a feedback memory",
                "and listed at the top of the index.",
                "",
                "Applied right away:",
                "",
                "- AB#2174 daily statistics freeze",
                "- AB#2175 binds page hides outages",
            ].joined(separator: "\n"),
            all[1].text
        )
        XCTAssertEqual("The memory records the link formats\nfor work items and pull requests.\n\nApply it in replies.", all[2].text)
        XCTAssertEqual("Ran 2 shell commands\nwrote 1 memory", all[3].text)
        XCTAssertEqual("quoted\nrows", all[5].text)
    }

    func testLeavesPlainRowsEmptyMarkersAndABareBarAlone() {
        XCTAssertEqual([], Blocks.find(["plain", "", "●", "│", "  just indented"]))
    }

    func testTellsWhichBlockARowIsIn() {
        let all = Blocks.find(frame)
        XCTAssertEqual(2, Blocks.at(all, row: 5)?.start)
        XCTAssertEqual(10, Blocks.at(all, row: 12)?.start)
        XCTAssertNil(Blocks.at(all, row: 22))
    }
}
