import XCTest
@testable import MuxwayProtocol

final class KeysTests: XCTestCase {
    func testABareAddressIsTheFirstHubsKey() {
        XCTAssertEqual(Keys.make("", "alice-laptop/work/1.0"), "alice-laptop/work/1.0")
        XCTAssertEqual(Keys.hub("alice-laptop/work/1.0"), "")
        XCTAssertEqual(Keys.address("alice-laptop/work/1.0"), "alice-laptop/work/1.0")
    }

    func testAKeyNamesItsHub() {
        let k = Keys.make("h2", "alice-laptop/work/1.0")
        XCTAssertEqual(k, "h2:alice-laptop/work/1.0")
        XCTAssertEqual(Keys.hub(k), "h2")
        XCTAssertEqual(Keys.address(k), "alice-laptop/work/1.0")
        XCTAssertTrue(Keys.valid(k))
    }

    func testAKeyOutsideTheGrammarIsRefused() {
        XCTAssertFalse(Keys.valid("H2:alice-laptop/work/1.0"))
        XCTAssertFalse(Keys.valid("h2:alice-laptop/../etc"))
        XCTAssertFalse(Keys.valid("h2:"))
        XCTAssertTrue(Keys.valid("alice-laptop/@review"))
    }
}
