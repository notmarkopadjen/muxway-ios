import SwiftUI
import XCTest
@testable import Muxway

/// The bars' edge comes from every screen's probe: a copy of a screen that goes must take away
/// its own report alone, never the one of the copy that replaced it.
@MainActor
final class ChromeTests: XCTestCase {
    func testAnOldCopyGoingLeavesTheNewCopysEdge() {
        let chrome = ChromeState()
        chrome.probe("pane new", edge: .trailing)
        chrome.probe("pane old", edge: .trailing)
        chrome.gone("pane old")
        XCTAssertEqual(chrome.edge, .trailing, "the bars fell back to rows when an old copy went")
    }

    func testTheEdgeGoesWhenNoScreenReportsOne() {
        let chrome = ChromeState()
        chrome.probe("list a", edge: .trailing)
        chrome.gone("list a")
        XCTAssertNil(chrome.edge)
        chrome.probe("list b", edge: nil)
        XCTAssertNil(chrome.edge)
    }
}
