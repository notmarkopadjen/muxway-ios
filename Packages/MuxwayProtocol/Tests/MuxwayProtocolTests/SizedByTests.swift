import XCTest
@testable import MuxwayProtocol

final class SizedByTests: XCTestCase {
    private func pane(_ extra: String) throws -> Pane {
        let panes = try Json.panes(#"""
            {"panes":[{"host":"alice-laptop","address":"alice-laptop/work/0.0","session":"work","window_index":0,"window":"shell",
            "pane_index":0,"pane_id":"%1","width":120,"height":30,"title":"","command":"bash","activity":1,"mode":"write"\#(extra)}]}
            """#)
        XCTAssertEqual(1, panes.count)
        return try XCTUnwrap(panes.first)
    }

    func testTheHolderIsReadWithItsNameLabelTimeAndWhetherItIsMine() throws {
        let p = try pane(#","sized_by":{"token":"web","client":"Chrome","at":1767225600,"mine":false}"#)
        XCTAssertEqual(SizedBy(token: "web", client: "Chrome", at: 1767225600, mine: false), p.sizedBy)
        XCTAssertEqual(true, try pane(#","sized_by":{"token":"phone","client":"","at":1,"mine":true}"#).sizedBy?.mine)
    }

    func testAnOlderHubOrNobodyGivesNull() throws {
        XCTAssertNil(try pane("").sizedBy)
    }

    func testAHostileHolderIsKeptPrintableAndShort() throws {
        let p = try pane(#","sized_by":{"token":"we\u0007b\u001b[31m","client":"\#(String(repeating: "x", count: 100))","at":-5,"mine":false}"#)
        let s = try XCTUnwrap(p.sizedBy)
        XCTAssertFalse(s.token.unicodeScalars.contains { $0.value < 0x20 })
        XCTAssertEqual(Label.max, s.client.utf16.count)
        XCTAssertEqual(0, s.at)
    }
}
