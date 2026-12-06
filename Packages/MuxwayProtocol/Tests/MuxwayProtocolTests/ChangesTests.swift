import XCTest
@testable import MuxwayProtocol

final class ChangesTests: XCTestCase {
    private let entries = [
        Change(path: "src/a.go", kind: "modified"), Change(path: "src/new.go", kind: "added", staged: true), Change(path: "src/moved.go", kind: "renamed", staged: true, from: "src/old.go"),
        Change(path: "src/gone.go", kind: "deleted"), Change(path: "notes.txt", kind: "untracked"), Change(path: "-rf", kind: "untracked"), Change(path: "docs/x/y.md", kind: "conflict"),
    ]

    func testTheTreeIsByDirectoryDirectoriesFirstAndSorted() {
        let t = Changes.tree(entries)
        XCTAssertEqual(["docs", "src"], t.dirs.map { $0.name })
        XCTAssertEqual(["-rf", "notes.txt"], t.files.map { $0.path })
        XCTAssertEqual(7, t.count)
        let src = t.dirs[1]
        XCTAssertEqual(4, src.count)
        XCTAssertEqual(["src/a.go", "src/gone.go", "src/moved.go", "src/new.go"], src.files.map { $0.path })
        XCTAssertEqual("x", t.dirs[0].dirs[0].name)
        XCTAssertEqual("docs/x", t.dirs[0].dirs[0].path)
        XCTAssertEqual("y.md", t.dirs[0].dirs[0].files[0].name)
    }

    func testTheCountsAndTheSummary() {
        let c = Changes.counts(entries)
        XCTAssertEqual(Changes.Counts(added: 3, changed: 2, deleted: 1, conflict: 1), c)
        XCTAssertEqual("+3 ~2 −1 !1", Changes.summary(c))
        XCTAssertEqual("✓", Changes.summary(Changes.counts([])))
        XCTAssertTrue(Changes.counts([]).clean)
        XCTAssertEqual("+", Changes.mark("untracked"))
        XCTAssertEqual("→", Changes.mark("renamed"))
        XCTAssertEqual("−", Changes.mark("deleted"))
    }

    func testWhatAChangeOpensAsAndHowADiffRowIsRead() {
        XCTAssertEqual(["file"], Changes.views("untracked"))
        XCTAssertEqual(["diff"], Changes.views("deleted"))
        XCTAssertEqual(["diff", "file"], Changes.views("modified"))
        XCTAssertEqual("h", Changes.rowKind("+++ b/src/a.go"))
        XCTAssertEqual("+", Changes.rowKind("+func A() {}"))
        XCTAssertEqual("-", Changes.rowKind("-old"))
        XCTAssertEqual("@", Changes.rowKind("@@ -1 +1,3 @@"))
        XCTAssertEqual("h", Changes.rowKind("diff --git a/x b/x"))
        XCTAssertEqual(" ", Changes.rowKind(" package a"))
    }

    func testAPathIsAskableAsListedAndNeverWithAControlCharacter() {
        XCTAssertTrue(Changes.askable("src/a.go"))
        XCTAssertTrue(Changes.askable("-rf"))
        XCTAssertTrue(Changes.askable("with space.txt"))
        XCTAssertFalse(Changes.askable(""))
        XCTAssertFalse(Changes.askable("a\nb"))
        XCTAssertFalse(Changes.askable("a\u{7}"))
        XCTAssertFalse(Changes.askable(String(repeating: "x", count: 1025)))
    }

    func testTheHubsAnswerIsReadDefensively() throws {
        let body = #"{"root":"/home/alice/work/muxway","branch":"main","ahead":1,"entries":[{"path":"src/a.go","kind":"modified"},{"path":"src/new.go","kind":"added","staged":true},{"path":"x","kind":"weird\u0007"},{"path":"","kind":"added"}]}"#
            .replacingOccurrences(of: #"{"path":"","kind":"added"}"#, with: #"{"path":"ok","kind":"deleted"}"#)
        let c = try Json.changes(body)
        XCTAssertEqual("muxway", c.repo)
        XCTAssertEqual("main", c.branch)
        XCTAssertEqual(1, c.ahead)
        XCTAssertEqual(["modified", "added", "modified", "deleted"], c.entries.map { $0.kind })
        XCTAssertTrue(c.entries[1].staged)
        let d = try Json.diff(#"{"diff":"+a\u001b[31m\n-b\tc","binary":false,"cut":true}"#)
        XCTAssertEqual("+a[31m\n-b\tc", d.diff)
        XCTAssertTrue(d.cut)
    }
}
