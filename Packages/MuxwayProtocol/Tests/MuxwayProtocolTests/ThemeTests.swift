import XCTest
@testable import MuxwayProtocol

/// s17: every pair of text and ground of every theme meets 4.5:1.
final class ThemeTests: XCTestCase {
    func testEveryTextPairOfEveryThemeMeetsFourPointFiveToOne() {
        for theme in ThemeTokens.all {
            for pair in theme.textPairs {
                let ratio = ThemeTokens.contrast(pair.text, pair.ground)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(theme.name): \(pair.name) is \(ratio)")
            }
        }
    }

    func testADirectorysPathIsWrittenInAnInkThatMeetsFourPointFiveToOne() {
        for theme in ThemeTokens.all {
            for name in Colours.names {
                let ink = theme.directoryInk(name)
                XCTAssertNotNil(ink, name)
                XCTAssertGreaterThanOrEqual(ThemeTokens.contrast(ink ?? 0, theme.background), 4.5, "\(theme.name): \(name)")
            }
            XCTAssertNil(theme.directoryInk(nil))
            XCTAssertNil(theme.directoryInk(Colours.none))
        }
        // The dark sets are written in their hue; on paper the two palest fall back to the ink.
        XCTAssertEqual(ThemeTokens.amber.directoryInk("gold"), 0xffc247)
        XCTAssertEqual(ThemeTokens.paper.directoryInk("green"), 0x0b5d2a)
        XCTAssertEqual(ThemeTokens.paper.directoryInk("gold"), ThemeTokens.paper.ink)
        XCTAssertEqual(ThemeTokens.paper.directoryInk("lime"), ThemeTokens.paper.ink)
    }

    func testFaintIsNotATextColour() {
        for theme in ThemeTokens.all {
            XCTAssertLessThan(ThemeTokens.contrast(theme.faint, theme.background), 4.5, theme.name)
            XCTAssertFalse(theme.textPairs.contains { $0.text == theme.faint }, theme.name)
        }
    }

    func testContrastOfBlackOnWhiteIsTwentyOne() {
        XCTAssertEqual(ThemeTokens.contrast(0x000000, 0xffffff), 21, accuracy: 0.01)
        XCTAssertEqual(ThemeTokens.contrast(0xffffff, 0xffffff), 1, accuracy: 0.001)
    }

    func testAmberIsTheDefaultAndAnUnknownNameFallsBackToIt() {
        XCTAssertEqual(ThemeTokens.all.first, .amber)
        XCTAssertEqual(ThemeTokens.named("green"), .green)
        XCTAssertEqual(ThemeTokens.named("neon"), .amber)
    }
}
