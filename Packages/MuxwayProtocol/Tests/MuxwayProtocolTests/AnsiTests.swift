import XCTest
@testable import MuxwayProtocol

final class AnsiTests: XCTestCase {
    private let red = Ansi.Style(fg: 1)

    func testKeepLeavesTextNewlinesTabsAndSgrOnly() {
        let hostile = "a\u{1b}]0;title\u{7}b\u{1b}]8;;http://x\u{1b}\\c\u{1b}[2J\u{1b}[H\u{1b}[31md\u{7}\u{0}\r\u{7f}\u{85}e\tf\n\u{1b}[?25h\u{1b}(Bg\u{1b}["
        XCTAssertEqual("ab\u{1b}]8;;http://x\u{1b}\\c\u{1b}[31mde   f\ng", Ansi.keep(hostile))
        XCTAssertEqual("abc\u{1b}[31mde   f\ng", Ansi.keep(hostile, links: false))
        XCTAssertEqual("abcde   f\ng", Ansi.plain(Ansi.keep(hostile)))
    }

    func testAProgramsLinkIsKeptOnlyAsHttpOrHttpsAndClosedByAnEmptyOne() {
        func osc(_ uri: String, _ label: String, _ end: String = "\u{1b}\\") -> String { "\u{1b}]8;;\(uri)\(end)\(label)\u{1b}]8;;\(end)" }
        let rows = Ansi.rows("see \(osc("https://example.com/x", "docs")) now", cols: 0)
        XCTAssertEqual(["see ", "docs", " now"], rows[0].map { $0.text })
        XCTAssertEqual("https://example.com/x", rows[0][1].style.href)
        XCTAssertNil(rows[0][0].style.href)
        XCTAssertNil(rows[0][2].style.href)
        XCTAssertEqual("https://example.com/x", Ansi.hrefAt(rows[0], col: 4))
        XCTAssertEqual("https://example.com/x", Ansi.hrefAt(rows[0], col: 7))
        XCTAssertNil(Ansi.hrefAt(rows[0], col: 3))
        XCTAssertNil(Ansi.hrefAt(rows[0], col: 8))
        XCTAssertNil(Ansi.hrefAt(rows[0], col: 40))
        // BEL ends it too, a parameter is ignored, and colour inside the label keeps the link.
        let bel = Ansi.rows("\u{1b}]8;id=7;http://example.com/y\u{7}la\u{1b}[31mbel\u{1b}[0m!\u{1b}]8;;\u{7}.", cols: 0)[0]
        XCTAssertEqual(["la", "bel", "!", "."], bel.map { $0.text })
        XCTAssertEqual(["http://example.com/y", "http://example.com/y", "http://example.com/y", nil], bel.map { $0.style.href })
        XCTAssertEqual(1, bel[1].style.fg)
        // The link carries over a wrapped row and a newline until it is closed.
        let wrapped = Ansi.rows("\(osc("https://example.com/a", "one\ntwo")) three", cols: 0)
        XCTAssertEqual("https://example.com/a", wrapped[1][0].style.href)
        XCTAssertNil(wrapped[1][1].style.href)
        // What the phone may not open leaves the label as text; an address it may not follow closes the one before.
        for bad in ["javascript:alert(1)", "file:///etc/passwd", "intent://x#Intent;end", "ftp://example.com/x", "https://", "http://x y", "http://x\u{1}y", "http://x\u{7f}", "https://example.com/" + String(repeating: "a", count: Ansi.maxHref), "mailto:alice@example.com", "HTTPS"] {
            let r = Ansi.rows("\(osc("https://example.com/ok", "ok"))\(osc(bad, "label"))", cols: 0)[0]
            XCTAssertEqual(["ok", "label"], r.map { $0.text }, bad)
            XCTAssertNil(r[1].style.href, bad)
            XCTAssertEqual("oklabel", Ansi.plain(Ansi.keep("\(osc("https://example.com/ok", "ok"))\(osc(bad, "label"))")), bad)
        }
        XCTAssertEqual("https://example.com/" + String(repeating: "a", count: Ansi.maxHref - 20), Ansi.target("https://example.com/" + String(repeating: "a", count: Ansi.maxHref - 20)))
        XCTAssertEqual("HTTP://EXAMPLE.COM/A", Ansi.target("HTTP://EXAMPLE.COM/A"))
        // A link left open runs to the end of the content; a lone opener with no address is a close.
        XCTAssertEqual("https://example.com/z", Ansi.rows("\u{1b}]8;;https://example.com/z\u{1b}\\no end", cols: 0)[0][0].style.href)
        XCTAssertNil(Ansi.rows("\u{1b}]8;;\u{1b}\\x", cols: 0)[0][0].style.href)
    }

    func testSgrWithLettersOrOtherFinalBytesIsDropped() {
        XCTAssertEqual("ab", Ansi.keep("a\u{1b}[31;?mb"))
        XCTAssertEqual("ab", Ansi.keep("a\u{1b}[31Kb"))
        XCTAssertEqual("amb", Ansi.keep("a\u{1b}[31;xmb"))
        XCTAssertEqual("a\u{1b}[mb", Ansi.keep("a\u{1b}[mb"))
    }

    func testBasicColoursBoldAndReset() {
        let rows = Ansi.rows("plain \u{1b}[1;31mbold red\u{1b}[0m back\u{1b}[92m bright\u{1b}[39m none", cols: 0)
        XCTAssertEqual(1, rows.count)
        let spans = rows[0]
        XCTAssertEqual(["plain ", "bold red", " back", " bright", " none"], spans.map { $0.text })
        XCTAssertEqual(Ansi.Style.plain, spans[0].style)
        XCTAssertEqual(Ansi.Style(fg: 1, bold: true), spans[1].style)
        XCTAssertEqual(Ansi.Style.plain, spans[2].style)
        XCTAssertEqual(Ansi.Style(fg: 10), spans[3].style)
        XCTAssertEqual(Ansi.Style.plain, spans[4].style)
    }

    func testExtendedColoursInBothForms() {
        let s = Ansi.rows("\u{1b}[38;5;208mx\u{1b}[48;2;1;2;3my\u{1b}[38:2::10:20:30mz\u{1b}[48:5:7mw", cols: 0)[0]
        XCTAssertEqual(208, s[0].style.fg)
        XCTAssertEqual(Ansi.rgb | 0x010203, s[1].style.bg)
        XCTAssertEqual(Ansi.rgb | (10 << 16) | (20 << 8) | 30, s[2].style.fg)
        XCTAssertEqual(7, s[3].style.bg)
    }

    func testAttributesSwitchOnAndOff() {
        let s = Ansi.rows("\u{1b}[2;3;4;7ma\u{1b}[22;23mb\u{1b}[24;27mc", cols: 0)[0]
        XCTAssertEqual(Ansi.Style(dim: true, italic: true, underline: true, inverse: true), s[0].style)
        XCTAssertEqual(Ansi.Style(underline: true, inverse: true), s[1].style)
        XCTAssertEqual(Ansi.Style.plain, s[2].style)
    }

    func testOddParametersAreHarmless() {
        let s = Ansi.rows("\u{1b}[999999;38;2;300;;5;38;9mx\u{1b}[38;2my\u{1b}[38;2;-1;0;0m", cols: 0)[0]
        XCTAssertEqual(1, s.count)
        XCTAssertEqual("xy", s.first?.text)
        XCTAssertEqual(Ansi.rgb | (255 << 16) | 5, s.first?.style.fg)
    }

    func testRowsAreCutAtTheWidthAndKeepTheirStyle() {
        let rows = Ansi.rows("ab\u{1b}[31mcdef\ng", cols: 3)
        XCTAssertEqual(3, rows.count)
        XCTAssertEqual(["ab", "c"], rows[0].map { $0.text })
        XCTAssertEqual(red, rows[0][1].style)
        XCTAssertEqual(["def"], rows[1].map { $0.text })
        XCTAssertEqual(red, rows[1][0].style)
        XCTAssertEqual("g", rows[2][0].text)
    }

    func testEmptyAndTrailingNewlineRows() {
        XCTAssertEqual(1, Ansi.rows("", cols: 0).count)
        XCTAssertTrue(Ansi.rows("", cols: 0)[0].isEmpty)
        XCTAssertEqual([["a"]], Ansi.rows("a\n", cols: 0).map { r in r.map { $0.text } })
        XCTAssertEqual([["a"], []], Ansi.rows("a\n\n", cols: 0).map { r in r.map { $0.text } })
        XCTAssertEqual(3, Ansi.rows("a\n\nb", cols: 0).count)
    }
}
