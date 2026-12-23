import XCTest
@testable import MuxwayProtocol

final class DirectoriesTests: XCTestCase {
    private func pane(_ command: String, cwd: String? = nil, alias: String = "") -> Pane {
        Pane(
            host: "alice-laptop", address: "alice-laptop/work/0.0", session: "work", windowIndex: 0, window: "main",
            paneIndex: 0, paneId: "%1", width: 96, height: 28, title: "", command: command, mode: "write",
            alias: alias, activity: 0, attention: nil, cwd: cwd
        )
    }

    /// A path a hub sent with an escape in it is no directory at all: no text of it is drawn.
    func testAPathWithAControlCharacterNeverReachesARow() throws {
        let panes = try Json.panes(#"{"panes":[{"session":"work","cwd":"/home/alice/x\u001b[2J"},{"session":"work","cwd":"/home/alice/src/app"}]}"#)
        XCTAssertEqual(2, panes.count)
        XCTAssertNil(panes[0].cwd)
        let width = Directories.column(panes.map(\.cwd))
        XCTAssertEqual("~/…/app".count, width)
        XCTAssertEqual(String(repeating: " ", count: width), Directories.cell(panes[0].cwd, width: width))
        XCTAssertFalse(Directories.matches(panes[0], filter: "2J"))
    }

    func testHomeIsATildeAndALongPathKeepsItsLastSegments() {
        XCTAssertEqual("/home/alice", Directories.home(of: "/home/alice/src"))
        XCTAssertEqual("/Users/alice", Directories.home(of: "/Users/alice"))
        XCTAssertEqual("/root", Directories.home(of: "/root/src"))
        XCTAssertNil(Directories.home(of: "/home"))
        XCTAssertNil(Directories.home(of: "/home/"))
        XCTAssertNil(Directories.home(of: "/rooted"))
        XCTAssertNil(Directories.home(of: "/srv/home/alice"))
        XCTAssertNil(Directories.home(of: "home/alice"))

        XCTAssertEqual("~", Directories.short("/home/alice"))
        XCTAssertEqual("~", Directories.short("/home/alice/"))
        XCTAssertEqual("~/src", Directories.short("/home/alice/src"))
        XCTAssertEqual("~/…/app", Directories.short("/home/alice/src/app"))
        XCTAssertEqual("~/…/web", Directories.short("/home/alice/src/muxway/web"))
        XCTAssertEqual("/", Directories.short("/"))
        XCTAssertEqual("/srv", Directories.short("/srv"))
        XCTAssertEqual("…/www", Directories.short("/srv/www"))
        // The longer form, as a wide list draws it.
        XCTAssertEqual("~/src/app", Directories.short("/home/alice/src/app", segments: 3))
        XCTAssertEqual("~/…/muxway/web/src", Directories.short("/home/alice/src/muxway/web/src", segments: 3))
        XCTAssertEqual("…/c/d/e", Directories.short("/a/b/c/d/e", segments: 3))
    }

    func testAHostsDirectoriesStandInOneColumn() {
        XCTAssertEqual(0, Directories.column([]))
        XCTAssertEqual(0, Directories.column([nil, nil]))
        XCTAssertEqual(7, Directories.column(["/home/alice/src/app", nil, "/home/alice"]))
        XCTAssertEqual(Directories.widest, Directories.column(["/home/alice/src/a-directory-with-a-long-name"]))

        XCTAssertEqual("~/…/app", Directories.cell("/home/alice/src/app", width: 7))
        XCTAssertEqual("~      ", Directories.cell("/home/alice", width: 7))
        XCTAssertEqual("       ", Directories.cell(nil, width: 7))
        XCTAssertEqual("", Directories.cell(nil, width: 0))
        let cut = Directories.cell("/home/alice/src/a-directory-with-a-long-name", width: Directories.widest)
        XCTAssertEqual("~/…/a-directo…", cut)
        XCTAssertEqual(Directories.widest, cut.count)
    }

    func testTheFilterReadsTheWholePath() {
        let app = pane("zsh", cwd: "/home/alice/src/app")
        let none = pane("zsh")
        XCTAssertTrue(Directories.matches(app, filter: ""))
        XCTAssertTrue(Directories.matches(none, filter: "  "))
        XCTAssertTrue(Directories.matches(app, filter: "zsh"))
        XCTAssertTrue(Directories.matches(app, filter: "alice-laptop/work"))
        // The whole path, not the shortened one: a segment the row does not show still matches.
        XCTAssertTrue(Directories.matches(app, filter: "src/app"))
        XCTAssertTrue(Directories.matches(app, filter: " SRC/App "))
        XCTAssertFalse(Directories.matches(app, filter: "src/api"))
        XCTAssertFalse(Directories.matches(app, filter: "~/"))
        XCTAssertFalse(Directories.matches(none, filter: "src"))
        XCTAssertTrue(Directories.matches(none, filter: "zsh"))
    }
}
