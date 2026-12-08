import XCTest
@testable import MuxwayProtocol

final class LinksTests: XCTestCase {
    private func hrefs(_ line: String) -> [String] { Links.find(line).map { $0.href } }

    func testFindsHttpAndHttpsRunsWithTheirPositions() {
        XCTAssertEqual(
            [Links.Link(start: 4, end: 29, href: "https://example.com/a?b=1"), Links.Link(start: 34, end: 56, href: "http://example.org/x#y")],
            Links.find("see https://example.com/a?b=1 and http://example.org/x#y now")
        )
        XCTAssertEqual(["HTTPS://EXAMPLE.COM/Up"], hrefs("HTTPS://EXAMPLE.COM/Up"))
    }

    func testAdmitsNoOtherScheme() {
        for s in [
            "javascript:alert(1)",
            "data:text/html,<script>alert(1)</script>",
            "ftp://example.com/f",
            "file:///etc/passwd",
            "mailto:alice@example.com",
            "https:// example.com",
            "https://",
            "https://.",
            "see http:/example.com and https:example.com",
        ] { XCTAssertEqual([], hrefs(s), s) }
    }

    func testLeavesTheSentenceItsPunctuationAndBrackets() {
        XCTAssertEqual(["https://example.com/x"], hrefs("(https://example.com/x)"))
        XCTAssertEqual(["https://example.com/y"], hrefs("https://example.com/y."))
        XCTAssertEqual(["https://example.com/z", "https://example.com/w"], hrefs("at https://example.com/z, then https://example.com/w;"))
        XCTAssertEqual(["https://example.com/v"], hrefs("<https://example.com/v>"))
        XCTAssertEqual(["https://example.com/q", "https://example.com/r"], hrefs("\"https://example.com/q\",\"https://example.com/r\""))
        XCTAssertEqual(["https://example.com/t"], hrefs("`https://example.com/t`"))
        XCTAssertEqual(["https://example.com/s"], hrefs("'https://example.com/s'."))
        XCTAssertEqual(["https://example.com/?a=1"], hrefs("https://example.com/?a=1))."))
    }

    func testKeepsABracketTheAddressOpened() {
        XCTAssertEqual(["https://example.com/a_(b)"], hrefs("https://example.com/a_(b)"))
        XCTAssertEqual(["https://example.com/a_(b)"], hrefs("(https://example.com/a_(b))"))
        XCTAssertEqual(["http://[2001:db8::1]"], hrefs("http://[2001:db8::1]"))
        XCTAssertEqual(["http://[2001:db8::1]/p"], hrefs("http://[2001:db8::1]/p."))
        XCTAssertEqual(["https://example.com/{x}"], hrefs("https://example.com/{x}]"))
    }

    func testARunStopsAtBlankSpaceOnly() {
        XCTAssertEqual(["https://example.com/long/path/that/is/cut"], hrefs("https://example.com/long/path/that/is/cut"))
        XCTAssertEqual(["https://example.com/a"], hrefs("https://example.com/a\tb"))
        XCTAssertEqual(["https://example.com/a"], hrefs("https://example.com/a b"))
    }

    func testTheLinkAtAColumn() {
        let line = "see https://example.com/m. now"
        XCTAssertNil(Links.at(line, col: 3))
        XCTAssertEqual("https://example.com/m", Links.at(line, col: 4)?.href)
        XCTAssertEqual("https://example.com/m", Links.at(line, col: 24)?.href)
        XCTAssertNil(Links.at(line, col: 25))
    }

    func testFindsInboxFilesByTheirNameAndPathsOfShownTypes() {
        let name = "20261025-102235-56fwge.png"
        XCTAssertEqual([name], Links.findFiles("what is wrong in /home/alice/.config/muxway/agent/inbox/\(name) ?").map { $0.name })
        XCTAssertEqual([name], Links.findFiles("see /tmp/\(name).").map { $0.name })
        XCTAssertEqual(["20261025-102235-d4e5f6.zip"], Links.findFiles("/i/20261025-102235-d4e5f6.zip").map { $0.name })
        // Any type since the host takes any: the extension is one short lowercase word.
        XCTAssertEqual(
            ["20261104-203000-k3m9ab.pcap", "20261104-203001-k3m9ac.py", "20261104-203002-k3m9ad.abcdefgh", "20261104-203003-k3m9ae.bin"],
            Links.findFiles("/i/20261104-203000-k3m9ab.pcap /i/20261104-203001-k3m9ac.py /i/20261104-203002-k3m9ad.abcdefgh /i/20261104-203003-k3m9ae.bin").map { $0.name }
        )
        for s in [name, "/tmp/\(name).exe", "/tmp/x\(name)", "/tmp/20261025-102235-56fwge.PNG", "/tmp/20261025-102235-56fwge.abcdefghi", "/tmp/20261025-102235-56fwge.a_b", "/tmp/20261025-102235-56fwge."] {
            XCTAssertEqual([], Links.findFiles(s), s)
        }
        XCTAssertEqual(
            ["docs/plans/2026-10-26-fit-keeps-still.md", "~/notes/todo.txt", "/var/log/app.log"],
            Links.findPaths("1. docs/plans/2026-10-26-fit-keeps-still.md: fit ignores, see ~/notes/todo.txt and /var/log/app.log.").map { $0.path }
        )
        XCTAssertEqual(["./out/report.csv", "../shot.PNG"], Links.findPaths("wrote ./out/report.csv (3 rows) and ../shot.PNG").map { $0.path })
        for s in ["README.md", "notes.txt in the dir", "keys/agent.key", "certs/host.crt", "config/x.env", "a/.env", "infra/prod.tfstate", "x/y.md-", "/usr/local"] {
            XCTAssertEqual([], Links.findPaths(s), s)
        }
        // Anything else under a root is a download: any extension links.
        XCTAssertEqual(["src/Makefile.am", "bin/a.exe", "out/x.md.bak"], Links.findPaths("see src/Makefile.am, Makefile, bin/a.exe and out/x.md.bak").map { $0.path })
        // The types of a project: sources, markup, config, archives, names without an extension.
        XCTAssertEqual(
            ["src/tx.py", "./Views/Home/Index.cshtml", "api/v1.proto", "ops/main.tf", "scripts/run.ps1", "out/a.diff", "src/Makefile", "./Dockerfile", "/opt/x/LICENSE", "~/dl/report.xlsx", "a/b.PY"],
            Links.findPaths("src/tx.py ./Views/Home/Index.cshtml api/v1.proto ops/main.tf scripts/run.ps1 out/a.diff src/Makefile ./Dockerfile /opt/x/LICENSE ~/dl/report.xlsx a/b.PY").map { $0.path }
        )
        XCTAssertEqual(true, Links.isImage(name))
        XCTAssertEqual(false, Links.isImage("20261025-102235-56fwge.pdf"))
    }

    func testTheColumnTellsAFileAPathAndAnAddressApart() {
        let line = "see https://example.com/20261025-102235-56fwge.png and /tmp/20261025-102235-56fwge.png and docs/a.md"
        XCTAssertNil(Links.fileAt(line, col: 30))
        XCTAssertEqual("20261025-102235-56fwge.png", Links.fileAt(line, col: 60)?.name)
        XCTAssertNil(Links.pathAt(line, col: 60))
        XCTAssertEqual("docs/a.md", Links.pathAt(line, col: line.unicodeScalars.count - 2)?.path)
        XCTAssertNil(Links.pathAt(line, col: 0))
    }
}
