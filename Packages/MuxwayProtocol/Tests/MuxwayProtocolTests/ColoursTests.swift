import XCTest
@testable import MuxwayProtocol

final class ColoursTests: XCTestCase {
    /// The worked examples of the core's `docs/ui-guideline.md` §1.5, which every client's tests check.
    func testTheWorkedExamplesFallWhereTheGuidelineSays() {
        let examples: [(String, Int64, String)] = [
            ("/home/alice/src/muxway", 0x97146dcd, "cyan"),
            ("/home/alice/src/muxway/web", 0xb9a82070, "violet"),
            ("/home/alice/src/app", 0x6d61a597, "green"),
            ("/home/alice", 0x9b3a5b7a, "azure"),
            ("/", 0x2a0c975e, "lime"),
            ("/srv/www", 0x3128c48f, "tan"),
            ("/home/bob/notes", 0x6312890b, "blue"),
        ]
        for (path, hash, name) in examples {
            XCTAssertEqual(hash, Colours.hash(path), path)
            XCTAssertEqual(name, Colours.ofPath(path), path)
            XCTAssertEqual(name, Colours.of(path), path)
        }
    }

    func testOneTrailingSlashIsRemovedAndNothingElseIsNormalised() {
        XCTAssertEqual(Colours.hash("/home/alice"), Colours.hash("/home/alice/"))
        XCTAssertEqual("/", Colours.normalise("/"))
        XCTAssertEqual("/home/alice/", Colours.normalise("/home/alice//"))
        // No case folding and no ~ expansion: another path, hashed as it stands.
        XCTAssertFalse(Colours.hash("/home/Alice") == Colours.hash("/home/alice"))
        // The bytes are UTF-8: a path outside ASCII is hashed by them, not by its characters.
        var h: Int64 = 2166136261
        for b in "/home/alice/café".utf8 { h = h ^ Int64(b); h = (h * 16777619) & 0xffffffff }
        XCTAssertEqual(h, Colours.hash("/home/alice/café"))
        XCTAssertEqual(12, Colours.names.count)
    }

    func testAPinWinsNoneTakesTheColourAwayAndAPaneWithoutADirectoryHasNone() {
        let path = "/home/alice/src/app"
        XCTAssertEqual("mint", Colours.of(path, pins: [path: "mint"]))
        // The pin is on the exact path: with or without the slash the listing gave, never a prefix.
        XCTAssertEqual("mint", Colours.of("\(path)/", pins: [path: "mint"]))
        XCTAssertEqual("violet", Colours.of("/home/alice/src/muxway/web", pins: ["/home/alice/src/muxway": "mint"]))
        XCTAssertNil(Colours.of(path, pins: [path: "none"]))
        // A word that is no name of the table is no pin: the formula stands.
        XCTAssertEqual("green", Colours.of(path, pins: [path: "crimson"]))
        XCTAssertNil(Colours.of(nil))
        XCTAssertNil(Colours.of(""))
    }

    func testEveryNameHasAHueForTheDarkThemesAndOneForPaper() {
        XCTAssertEqual(0x3ad6ff, Colours.rgb("cyan", paper: false))
        XCTAssertEqual(0x0b5f73, Colours.rgb("cyan", paper: true))
        XCTAssertEqual(0xffc247, Colours.rgb("gold", paper: false))
        XCTAssertEqual(0x6b4f1f, Colours.rgb("tan", paper: true))
        for n in Colours.names { XCTAssertNotNil(Colours.rgb(n, paper: false)); XCTAssertNotNil(Colours.rgb(n, paper: true)) }
        XCTAssertNil(Colours.rgb("none", paper: false))
        XCTAssertNil(Colours.rgb(nil, paper: false))
        XCTAssertNil(Colours.rgb("crimson", paper: true))
    }

    func testTheMapKeepsOnlyWhatTheHubWouldAndNoMoreThanItHolds() throws {
        let m = try Json.colours(#"{"colours":{"/home/alice/src/app":"mint","/home/alice/tmp":"none","relative/path":"gold","/home/alice/../bob":"gold","#
            + "\n            "
            + #""/home/alice/x":"crimson","/home/alice/n":7,"/home/al\u0007ice":"gold","/"# + String(repeating: "p", count: 1100) + #"":"gold"},"rev":7}"#)
        XCTAssertEqual(["/home/alice/src/app": "mint", "/home/alice/tmp": "none"], m.colours)
        XCTAssertEqual(7, m.rev)
        XCTAssertEqual(ColourMap(), try Json.colours(#"{"colours":{},"rev":0}"#))
        XCTAssertEqual(ColourMap(), try Json.colours(#"{"rev":-4}"#))
        let many = (1...300).map { #""/home/alice/d\#($0)":"gold""# }.joined(separator: ",")
        XCTAssertEqual(Colours.maxEntries, try Json.colours(#"{"colours":{\#(many)},"rev":1}"#).colours.count)
        XCTAssertTrue(Colours.validPath("/"))
        XCTAssertFalse(Colours.validPath(""))
        XCTAssertFalse(Colours.validPath("/a/../b"))
        XCTAssertTrue(Colours.validPath("/a/..b"))
    }
}
