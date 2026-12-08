import XCTest
@testable import MuxwayProtocol

final class KeysTests: XCTestCase {
    func testAKeyIsTheHubAndTheAddress() {
        XCTAssertEqual("h1:alice-laptop/work/0.0", Keys.make("h1", "alice-laptop/work/0.0"))
        XCTAssertEqual("h1", Keys.hub("h1:alice-laptop/work/0.0"))
        XCTAssertEqual("alice-laptop/work/0.0", Keys.address("h1:alice-laptop/work/0.0"))
    }

    func testABareAddressIsTheFirstHubs() {
        XCTAssertEqual("alice-laptop/work/0.0", Keys.make("", "alice-laptop/work/0.0"))
        XCTAssertEqual("", Keys.hub("alice-laptop/work/0.0"))
        XCTAssertEqual("alice-laptop/work/0.0", Keys.address("alice-laptop/work/0.0"))
        XCTAssertTrue(Keys.valid("alice-laptop/work/0.0"))
    }

    func testOnlyWellShapedKeysAreValid() {
        XCTAssertTrue(Keys.valid("h1:alice-laptop/work/0.0"))
        XCTAssertTrue(Keys.valid("abcdefgh:alice-laptop/@build"))
        XCTAssertFalse(Keys.valid("H1:alice-laptop/work/0.0"))
        XCTAssertFalse(Keys.valid("toolongtoolongtoo:alice-laptop/work/0.0"))
        XCTAssertFalse(Keys.valid("h1:../etc/passwd"))
        XCTAssertFalse(Keys.valid("h1:"))
        XCTAssertFalse(Keys.valid(""))
        XCTAssertFalse(Keys.valid("h1:a:alice-laptop/work/0.0"))
    }

    // The three below are not in the Kotlin: the cases this file had before the port.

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
