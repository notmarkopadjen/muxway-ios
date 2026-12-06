import XCTest
@testable import MuxwayProtocol

final class InputTests: XCTestCase {
    private func json(_ s: String) -> WireValue? { WireValue.object(of: Data(s.utf8)) }

    func testPrintableDropsEveryControlCharacter() {
        XCTAssertEqual("echo hi", Input.printable("echo\u{0} \u{1b}[31mhi\r\n\t\u{7f}\u{85}"))
        XCTAssertEqual("ünïcödé ok", Input.printable("ünïcödé ok"))
    }

    func testTypedKeepsOnlyTheNewline() {
        XCTAssertEqual("echo hi\n", Input.typed("echo\u{0} \u{1b}[31mhi\r\n\t\u{7f}\u{85}"))
        XCTAssertEqual("one\ntwo", Input.typed("one\r\ntwo"))
        XCTAssertEqual("", Input.typed("\u{1b}[200~\u{1b}[201~"))
    }

    func testScreenKeepsNewlinesAndExpandsTabs() {
        XCTAssertEqual("a       b\nc", Input.screen("a\tb\r\n\u{7}c\u{1b}[0m"))
        XCTAssertEqual("title and text", Input.screen("\u{1b}]0;window\u{7}title \u{1b}]2;x\u{1b}\\and \u{1b}(Btext"))
        XCTAssertEqual("cut", Input.screen("cut\u{1b}["))
        XCTAssertEqual("abcdefgh        x", Input.screen("abcdefgh\tx"))
    }

    func testWrapCutsLongRowsAndKeepsEmptyOnes() {
        XCTAssertEqual(["abcd", "ef", "", "gh"], Input.wrap(["abcdef", "", "gh"], 4))
        XCTAssertEqual(["abcdef"], Input.wrap(["abcdef"], 0))
    }

    func testKeysAreTheProtocolsGrammar() {
        for (name, _) in Input.keys { XCTAssertTrue(Input.isKey(name), name) }
        for name in ["C-a", "C-M-Delete", "S-Up", "M-S-F5", "KP7", "C-KPEnter", "M-x", "C-[", "M-\\", "M-'", "S-Tab"] {
            XCTAssertTrue(Input.isKey(name), name)
        }
        for name in ["", "a", "A", "C-", "C-;", "M-;", "F13", "S-a", "M-C-a", "C-C-a", "KP10", "C-\u{1b}",
                     "C-a;kill-server", "Up\n", "enter", "IC", "C-é", "M-#", String(repeating: "C-", count: 9) + "a"] {
            XCTAssertFalse(Input.isKey(name), name)
        }
    }

    func testJsonBodiesEscapeWhatTheUserTyped() {
        XCTAssertEqual("{\"text\":\"say \\\"hi\\\" \\\\ done\"}", Json.text("say \"hi\" \\ done"))
        XCTAssertEqual("{\"key\":\"C-c\"}", Json.key("C-c"))
    }

    func testAWheelCountGoesInTheBodyOnlyAboveOne() {
        let counted = json(Json.mouse("wheeldown", x: 5, y: 3, count: 10))?["mouse"]
        XCTAssertEqual([.string("wheeldown"), .int(5), .int(3), .int(10)], [counted?["button"], counted?["x"], counted?["y"], counted?["count"]])
        let one = json(Json.mouse("wheelup", x: 5, y: 3, count: 1))?["mouse"]
        XCTAssertNotNil(one)
        XCTAssertNil(one?["count"])
        let left = json(Json.mouse("left", x: 5, y: 3))?["mouse"]
        XCTAssertNotNil(left)
        XCTAssertNil(left?["count"])
        XCTAssertTrue(Input.isMouse("wheelup", 1, 1, 50))
        XCTAssertTrue(Input.isMouse("left", 1, 1, 1))
        for (button, count) in [("wheelup", 0), ("wheeldown", 51), ("left", 2), ("right", 2), ("laser", 1)] {
            XCTAssertFalse(Input.isMouse(button, 1, 1, count), "\(button) \(count)")
        }
    }

    /// Input carries this device's label, as a resize does: the host gives a window back to the
    /// client whose command lands in it. Absent without one, so an older hub reads the body it
    /// knows.
    func testInputCarriesTheClientLabel() {
        XCTAssertEqual("Pixel 9", json(Json.text("ls", client: "Pixel 9"))?.optString("client"))
        XCTAssertEqual("ls", json(Json.text("ls", client: "Pixel 9"))?.optString("text"))
        XCTAssertEqual("Pixel 9", json(Json.key("Enter", client: "Pixel 9"))?.optString("client"))
        XCTAssertEqual("Pixel 9", json(Json.mouse("left", x: 5, y: 3, count: 1, client: "Pixel 9"))?.optString("client"))
        for body in [Json.text("ls"), Json.key("Enter"), Json.mouse("left", x: 5, y: 3)] {
            let o = json(body)
            XCTAssertNotNil(o, body)
            XCTAssertNil(o?["client"], body)
        }
    }
}
