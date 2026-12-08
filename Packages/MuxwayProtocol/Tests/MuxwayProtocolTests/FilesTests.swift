import XCTest
@testable import MuxwayProtocol

final class FilesTests: XCTestCase {
    func testTheTypeComesFromTheResolverOrTheNameElseBytes() {
        XCTAssertEqual("image/png", Files.type("image/png", name: "shot.png"))
        XCTAssertEqual("image/png", Files.type("IMAGE/PNG; charset=binary", name: "x"))
        XCTAssertEqual("image/jpeg", Files.type(nil, name: "photo.JPG"))
        XCTAssertEqual("image/jpeg", Files.type("application/octet-stream", name: "photo.jpeg"))
        XCTAssertEqual("text/markdown", Files.type(nil, name: "notes.md"))
        XCTAssertEqual("application/json", Files.type("", name: "a.b.json"))
        XCTAssertEqual("application/pdf", Files.type("application/pdf", name: nil))
        XCTAssertEqual("application/zip", Files.type(nil, name: "tool.zip"))
        XCTAssertEqual("application/zip", Files.type("application/zip", name: "x"))
        let others: [(String?, String)] = [("image/svg+xml", "a.svg"), ("text/html", "a.html"), ("application/x-sh", "a.sh"), (nil, "a.exe"), (nil, "noext"), (nil, "dot."), ("text/x-python", "a.py")]
        for other in others {
            XCTAssertEqual(Files.octet, Files.type(other.0, name: other.1), "\(other.0 ?? "nil") \(other.1)")
        }
        XCTAssertEqual("text/plain", Files.type("text/plain", name: "notes"))
        XCTAssertEqual(9, Files.mimes.count)
    }

    func testTheExtensionIsOneShortLowercaseWordOrNothing() {
        XCTAssertEqual("pcap", Files.ext("capture.pcap"))
        XCTAssertEqual("py", Files.ext("a.PY"))
        XCTAssertEqual("gz", Files.ext("x.TAR.GZ"))
        XCTAssertEqual("abcdefgh", Files.ext("x.abcdefgh"))
        XCTAssertEqual("png", Files.ext("shot.png"))
        let bads: [String?] = ["../../x.sh/", "x.", ".bashrc", "x.abcdefghi", "x.p y", "Makefile", "x.p/y", "x.é", "x.a_b", "x.a-b", nil, ""]
        for bad in bads {
            XCTAssertNil(Files.ext(bad), bad ?? "nil")
        }
    }

    func testTheCapIsEightMiBAndSizesRead() {
        XCTAssertTrue(Files.fits(0))
        XCTAssertTrue(Files.fits(8 << 20))
        XCTAssertFalse(Files.fits((8 << 20) + 1))
        XCTAssertFalse(Files.fits(-1))
        XCTAssertEqual("48 B", Files.size(48))
        XCTAssertEqual("2.1 KiB", Files.size(2150))
        XCTAssertEqual("8.0 MiB", Files.size(8 << 20))
    }

    func testTheProgressLineShowsACleanShortName() {
        XCTAssertEqual("⇪ shot.png · 2.1 KiB…", Files.progress("shot.png", bytes: 2150))
        XCTAssertEqual("⇪ file · 1 B…", Files.progress("\u{1b}[31m\u{7}", bytes: 1))
        let long = String(repeating: "a", count: 80) + ".png"
        XCTAssertEqual(Files.maxName, Files.shown(long).utf16.count)
        XCTAssertTrue(Files.shown(long).hasSuffix("…"))
    }

    func testThePathLandsOnTheLineWithASpaceAfterIt() {
        let path = "/home/alice/.config/muxway/agent/inbox/20261025-102235-56fwge.png"
        XCTAssertEqual("\(path) ", Files.onLine("", path: path))
        XCTAssertEqual("what is wrong in \(path) ", Files.onLine("what is wrong in", path: path))
        XCTAssertEqual("what is wrong in \(path) ", Files.onLine("what is wrong in ", path: path))
        XCTAssertEqual("a \(path) b \(path) ", Files.onLine(Files.onLine("a", path: path) + "b", path: path))
        XCTAssertEqual("first\n\(path) ", Files.onLine("first\n", path: path))
    }

    func testTheMultipartBodyHasOnePartNamedFileAndNeverThePhonesName() throws {
        let data = Data([0x89, UInt8(ascii: "P"), UInt8(ascii: "N"), UInt8(ascii: "G"), UInt8(ascii: "\r"), UInt8(ascii: "\n"), 0, 0x1a, UInt8(ascii: "-"), UInt8(ascii: "-")])
        let m = try Files.multipart(data, type: "image/png", boundary: "boundary0123456789ab")
        XCTAssertEqual("multipart/form-data; boundary=boundary0123456789ab", m.contentType)
        let head = Data("--boundary0123456789ab\r\nContent-Disposition: form-data; name=\"file\"; filename=\"file\"\r\nContent-Type: image/png\r\n\r\n".utf8)
        let tail = Data("\r\n--boundary0123456789ab--\r\n".utf8)
        XCTAssertEqual(head.count + data.count + tail.count, m.body.count)
        XCTAssertEqual(head, Data(m.body.prefix(head.count)))
        XCTAssertEqual(data, Data(m.body.dropFirst(head.count).prefix(data.count)))
        XCTAssertEqual(tail, Data(m.body.dropFirst(head.count + data.count)))
        // A boundary the caller did not choose is long, random and plain.
        let a = try Files.multipart(data, type: "text/plain")
        let b = try Files.multipart(data, type: "text/plain")
        let boundaryOf = { (x: Files.Multipart) -> String in x.contentType.components(separatedBy: "boundary=").dropFirst().joined(separator: "boundary=") }
        XCTAssertEqual(32, boundaryOf(a).count)
        XCTAssertTrue(boundaryOf(a).allSatisfy { $0.isLetter || $0.isNumber })
        XCTAssertFalse(boundaryOf(a) == boundaryOf(b))
        XCTAssertThrowsError(try Files.multipart(data, type: "image/svg+xml"))
        XCTAssertThrowsError(try Files.multipart(data, type: Files.octet, ext: "a/b"))
        XCTAssertThrowsError(try Files.multipart(data, type: Files.octet, ext: "Py"))
        // Bytes of a kind the host does not know travel with the name's extension and nothing else of the name.
        let any = try Files.multipart(data, type: Files.octet, ext: "pcap", boundary: "boundary0123456789ab")
        XCTAssertTrue(any.body.starts(with: Data("--boundary0123456789ab\r\nContent-Disposition: form-data; name=\"file\"; filename=\"file.pcap\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8)))
        XCTAssertThrowsError(try Files.multipart(Data(count: Files.maxBytes + 1), type: "text/plain"))
        XCTAssertThrowsError(try Files.multipart(data, type: "text/plain", boundary: "short"))
        XCTAssertThrowsError(try Files.multipart(data, type: "text/plain", ext: "has-a-dash-and-is-long-enough"))
    }
}
