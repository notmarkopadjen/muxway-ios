import XCTest
@testable import MuxwayProtocol

final class HubUrlTests: XCTestCase {
    private func ok(_ raw: String, debug: Bool = false, file: StaticString = #filePath, line: UInt = #line) -> String? {
        let r = HubUrl.check(raw, debug: debug)
        XCTAssertNil(r.why, raw, file: file, line: line)
        return r.url
    }

    private func bad(_ raw: String, debug: Bool = false, file: StaticString = #filePath, line: UInt = #line) -> String? {
        let r = HubUrl.check(raw, debug: debug)
        XCTAssertNil(r.url, raw, file: file, line: line)
        return r.why
    }

    func testHttpsIsNormalised() {
        XCTAssertEqual("https://hub.example.com", ok("https://hub.example.com/"))
        XCTAssertEqual("https://hub.example.com:8443/mux", ok(" hub.example.com:8443/mux/ "))
        XCTAssertEqual("https://hub.example.com", ok("HTTPS://hub.example.com"))
    }

    // The Kotlin takes plain HTTP to loopback in every build; here only a debug build does.
    func testPlainHttpOnlyToLoopback() {
        XCTAssertEqual("http://127.0.0.1:7600", ok("http://127.0.0.1:7600", debug: true))
        XCTAssertEqual("http://localhost:7600", ok("http://localhost:7600", debug: true))
        XCTAssertEqual("http://[::1]:7600", ok("http://[::1]:7600", debug: true))
        XCTAssertNotNil(bad("http://hub.example.com"))
        XCTAssertNotNil(bad("http://192.0.2.10:7600"))
        XCTAssertNotNil(bad("http://hub.example.com", debug: true))
        XCTAssertNotNil(bad("http://192.0.2.10:7600", debug: true))
    }

    // The Kotlin's test of the emulator's host, which this client has none of: what the flag
    // admits is loopback, only when asked, and nothing else in the clear.
    func testLoopbackIsPlainHttpOnlyWhenAsked() {
        XCTAssertNotNil(bad("http://127.0.0.1:7600"))
        XCTAssertNotNil(bad("http://localhost:7600"))
        XCTAssertNotNil(bad("http://[::1]:7600"))
        let r = HubUrl.check("http://127.0.0.1:7600", debug: true)
        XCTAssertNil(r.why)
        XCTAssertEqual("http://127.0.0.1:7600", r.url)
        // The emulator's route to its host is another machine here.
        XCTAssertNotNil(bad("http://10.0.2.2:7600", debug: true))
        XCTAssertNotNil(HubUrl.check("http://192.0.2.10:7600", debug: true).why)
        XCTAssertEqual("https://hub.example.com", HubUrl.check("hub.example.com", debug: true).url)
        // A name that only starts or ends like loopback is not it.
        XCTAssertNotNil(bad("http://localhost.example.com:7600", debug: true))
        XCTAssertNotNil(bad("http://127.0.0.1.example.com", debug: true))
        XCTAssertNotNil(bad("http://localhost@hub.example.com", debug: true))
    }

    func testOddUrlsAreRefused() {
        XCTAssertNotNil(bad(""))
        XCTAssertNotNil(bad("ftp://hub.example.com"))
        XCTAssertNotNil(bad("https://alice@hub.example.com"))
        XCTAssertNotNil(bad("https://hub.example.com/?x=1"))
        XCTAssertNotNil(bad("https://hub.example.com/#frag"))
        XCTAssertNotNil(bad("https://"))
    }

    // Not in the Kotlin, whose URLs the platform's parser reads: here the reading is this file's own.
    func testTheReasonsAreTheOtherClientsAndNothingLooseIsAUrl() {
        XCTAssertEqual("Hub URL is empty", bad("  "))
        XCTAssertEqual("Only https", bad("ftp://hub.example.com"))
        XCTAssertEqual("No user name in the URL", bad("https://alice@hub.example.com"))
        XCTAssertEqual("No query in the URL", bad("https://hub.example.com/?x=1"))
        XCTAssertEqual("No query in the URL", bad("https://hub.example.com/#frag"))
        XCTAssertEqual("Plain HTTP only to localhost", bad("http://hub.example.com"))
        for raw in ["https://", "https:///mux", "https://hub example.com", "https://hub_example.com", "https://hub.example.com:port",
                    "https://hub.example.com/a b", "https://hub.example.com/%zz", "https:hub.example.com//x://", "://hub.example.com",
                    "https://[::1", "https://-hub.example.com", "https://hub..example.com"] {
            XCTAssertEqual("Not a URL", bad(raw), raw)
        }
        XCTAssertEqual("https://hub.example.com/mux%20way", ok("https://hub.example.com/mux%20way/"))
        XCTAssertEqual("https://192.0.2.10:8443", ok("192.0.2.10:8443"))
        XCTAssertEqual("https://[2001:db8::1]:8443", ok("https://[2001:db8::1]:8443/"))
        XCTAssertEqual("https://hub.example.com", ok("https://hub.example.com:/"))
    }
}
