import XCTest
@testable import MuxwayProtocol

final class LabelTests: XCTestCase {
    func testAModelIsKeptAsItIs() {
        XCTAssertEqual("Pixel 9 Pro Fold", Label.of("Pixel 9 Pro Fold"))
        XCTAssertEqual("SM-F956B", Label.of("SM-F956B"))
    }

    func testNothingUsableGivesPhone() {
        XCTAssertEqual("phone", Label.of(nil))
        XCTAssertEqual("phone", Label.of(""))
        XCTAssertEqual("phone", Label.of("   "))
        XCTAssertEqual("phone", Label.of("телефон"))
    }

    func testTheLabelIsAsciiPrintableTrimmedAndBounded() {
        XCTAssertEqual("Pixel 9", Label.of("  Pixel\t9\n "))
        XCTAssertEqual("Pixel9", Label.of("Pixel\u{7}9 \u{e9}"))
        let long = Label.of(String(repeating: "A", count: 40))
        XCTAssertEqual(Label.max, long.utf16.count)
        XCTAssertTrue(long.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value <= 0x7e })
        // A cut that ends on a blank is trimmed again.
        XCTAssertEqual(String(repeating: "A", count: 31), Label.of(String(repeating: "A", count: 31) + " " + String(repeating: "B", count: 10)))
    }

    func testAResizeBodyCarriesTheLabelOnlyWhenGiven() {
        XCTAssertTrue(Json.size(80, rows: 24, client: "Pixel 9").contains("\"client\":\"Pixel 9\""))
        XCTAssertTrue(!Json.size(80, rows: 24).contains("client"))
        XCTAssertTrue(!Json.size(80, rows: 24, client: "").contains("client"))
    }
}
