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

    /// The owner's folded Duo, 2026-12-28: no report of an edge was left, the bars were rows,
    /// and the 84 pt the system keeps free at the right stood empty beside them.
    func testWithNoEdgeReportedTheBarsStandAtTheSideTheWindowKeepsFree() {
        let chrome = ChromeState()
        chrome.setEdges(WindowEdges(size: CGSize(width: 466, height: 678), safe: UIEdgeInsets(top: 0, left: 0, bottom: 34, right: 84)))
        XCTAssertNil(chrome.edge)
        XCTAssertEqual(chrome.side, .trailing)
        chrome.setEdges(WindowEdges(size: CGSize(width: 678, height: 466), safe: UIEdgeInsets(top: 0, left: 84, bottom: 34, right: 0)))
        XCTAssertEqual(chrome.side, .leading)
    }

    func testAnOrdinaryPhoneHasNoColumnInEitherOrientation() {
        let chrome = ChromeState()
        chrome.setEdges(WindowEdges(size: CGSize(width: 402, height: 874), safe: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0)))
        XCTAssertNil(chrome.side)
        chrome.setEdges(WindowEdges(size: CGSize(width: 874, height: 402), safe: UIEdgeInsets(top: 0, left: 62, bottom: 20, right: 62)))
        XCTAssertNil(chrome.side)
    }

    func testAReportedEdgeComesFirst() {
        let chrome = ChromeState()
        chrome.setEdges(WindowEdges(size: CGSize(width: 951, height: 669), safe: UIEdgeInsets(top: 0, left: 0, bottom: 34, right: 0)))
        chrome.probe("list a", edge: .trailing)
        XCTAssertEqual(chrome.side, .trailing)
    }
}
