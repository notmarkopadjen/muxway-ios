import XCTest
@testable import MuxwayProtocol

final class ChordsTests: XCTestCase {
    func testCtrlWithABracketIsThePaneChordByCodeOrByCharacter() {
        XCTAssertEqual(1, Chords.pane(true, alt: false, shift: false, meta: false, code: "]", char: "]"))
        XCTAssertEqual(-1, Chords.pane(true, alt: false, shift: false, meta: false, code: "[", char: "["))
        // A layout whose bracket sits on another key: the character tells.
        XCTAssertEqual(1, Chords.pane(true, alt: false, shift: false, meta: false, code: nil, char: "]"))
        XCTAssertEqual(-1, Chords.pane(true, alt: false, shift: false, meta: false, code: "9", char: "["))
        // The code alone tells when the character is none (Ctrl eats it on some keyboards).
        XCTAssertEqual(1, Chords.pane(true, alt: false, shift: false, meta: false, code: "]", char: nil))
    }

    func testAnyOtherModifierOrKeyIsNoChord() {
        XCTAssertEqual(0, Chords.pane(false, alt: false, shift: false, meta: false, code: "]", char: "]"))
        XCTAssertEqual(0, Chords.pane(true, alt: true, shift: false, meta: false, code: "]", char: "]"))
        XCTAssertEqual(0, Chords.pane(true, alt: false, shift: true, meta: false, code: "]", char: "}"))
        XCTAssertEqual(0, Chords.pane(true, alt: false, shift: false, meta: true, code: "]", char: "]"))
        XCTAssertEqual(0, Chords.pane(true, alt: false, shift: false, meta: false, code: "c", char: "c"))
        XCTAssertEqual(0, Chords.pane(true, alt: false, shift: false, meta: false, code: nil, char: nil))
    }
}
