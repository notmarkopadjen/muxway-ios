import XCTest
@testable import MuxwayProtocol

final class SetupTests: XCTestCase {
    private let token = "mxt_0123456789abcdefghijklmnopqrstuvwxyzABCDEFG"

    func testACodeGivesHubAndToken() {
        let c = Setup.parse("muxway://connect?hub=https://hub.example.com&token=\(token)")
        XCTAssertEqual("https://hub.example.com", c?.hub)
        XCTAssertEqual(token, c?.token)
    }

    func testPercentEncodingIsUndoneAndUnknownFieldsIgnored() {
        let c = Setup.parse("muxway://connect?x=1&hub=https%3A%2F%2Fhub.example.com%3A8443%2Fmux&token=\(token)&=bad")
        XCTAssertEqual("https://hub.example.com:8443/mux", c?.hub)
        XCTAssertEqual(token, c?.token)
    }

    func testAnythingElseIsNotACode() {
        XCTAssertNil(Setup.parse(""))
        XCTAssertNil(Setup.parse("https://hub.example.com"))
        XCTAssertNil(Setup.parse("MUXWAY://connect?hub=https://hub.example.com&token=\(token)"))
        XCTAssertNil(Setup.parse("muxway://connect?hub=https://hub.example.com"))
        XCTAssertNil(Setup.parse("muxway://connect?token=\(token)"))
        XCTAssertNil(Setup.parse("muxway://connect?hub=&token=\(token)"))
        XCTAssertNil(Setup.parse("muxway://connect?hub=https://hub.example.com&token=mxt_%0Aabc"))
        XCTAssertNil(Setup.parse("muxway://connect?hub=https://hub.example.com&token=mxt_\u{7}abc"))
        XCTAssertNil(Setup.parse("muxway://connect?hub=https://hub.example.com&token=mxt_%zz"))
        XCTAssertNil(Setup.parse("muxway://connect?hub=https://hub.example.com&token=mxt_%ff"))
        XCTAssertNil(Setup.parse("muxway://connect?hub=https://hub.example.com&token=" + String(repeating: "a", count: 2000)))
    }
}
