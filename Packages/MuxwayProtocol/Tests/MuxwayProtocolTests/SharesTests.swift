import XCTest
@testable import MuxwayProtocol

final class SharesTests: XCTestCase {
    private func pane(_ address: String, _ id: String, host: String = "alice-laptop") -> Pane {
        Pane(host: host, address: address, session: "work", windowIndex: 0, window: "shell", paneIndex: 0, paneId: id, width: 80, height: 24,
             title: "", command: "bash", mode: "write", alias: "", activity: 0, attention: nil, hub: "a")
    }

    private func share(_ id: String, _ host: String, _ paneId: String) -> Share {
        Share(id: id, url: "https://hub.example.com/s/\(id)", password: "", expires: 1767225600, host: host, paneId: paneId, address: "", watching: 0)
    }

    /// A generator that always gives the most it can: the last letter of any alphabet.
    private struct Stuck: RandomNumberGenerator {
        mutating func next() -> UInt64 { .max }
    }

    func testASuggestedPasswordIsThreeGroupsOfFourFromTheHubsAlphabetAndSeldomTheSame() {
        let shape = Rx("^[a-z2-7]{4}-[a-z2-7]{4}-[a-z2-7]{4}$")
        let made = (1...50).map { _ in Shares.suggest() }
        XCTAssertTrue(made.allSatisfy { shape.matches($0) })
        XCTAssertTrue(made.allSatisfy { Shares.validPassword($0) })
        XCTAssertTrue(Set(made).count > 45)
        var stuck = Stuck()
        XCTAssertEqual("7777-7777-7777", Shares.suggest(&stuck))
    }

    func testAPasswordIsEightToSixtyFourPrintableCharacters() {
        XCTAssertFalse(Shares.validPassword("seven77"))
        XCTAssertTrue(Shares.validPassword("eight888"))
        XCTAssertTrue(Shares.validPassword(String(repeating: "x", count: 64)))
        XCTAssertFalse(Shares.validPassword(String(repeating: "x", count: 65)))
        XCTAssertFalse(Shares.validPassword("with\tab-in-it"))
        XCTAssertFalse(Shares.validPassword("with\u{7}bell"))
        XCTAssertTrue(Shares.validPassword("with space ok"))
    }

    func testAPanesSharesAreFoundByHostAndPaneIdAndTheLifetimesAreThree() {
        let shares = [share("one", "alice-laptop", "%3"), share("two", "bob-server", "%3"), share("three", "alice-laptop", "%5"), share("four", "alice-laptop", "%3")]
        XCTAssertEqual(["one", "four"], Shares.of(shares, pane: pane("alice-laptop/work/0.0", "%3")).map { $0.id })
        XCTAssertEqual([], Shares.of(shares, pane: pane("alice-laptop/work/0.1", "%9")))
        XCTAssertEqual([3600, 86400, 604800], Shares.lifetimes.map { $0.seconds })
        XCTAssertTrue(Shares.id.matches("3nK_abc-DEF"))
        XCTAssertFalse(Shares.id.matches("../x"))
        XCTAssertFalse(Shares.id.matches(""))
    }

    func testUntilNamesTheDayAndTheTime() throws {
        XCTAssertEqual("Jan 1, 00:00", Shares.until(1767225600, zone: try XCTUnwrap(TimeZone(identifier: "UTC"))))
        XCTAssertEqual("Jan 1, 01:00", Shares.until(1767225600, zone: try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))))
    }
}
