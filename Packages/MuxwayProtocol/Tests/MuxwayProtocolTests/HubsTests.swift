import XCTest
@testable import MuxwayProtocol

final class HubsTests: XCTestCase {
    func testAListSurvivesEncodingAndDecoding() {
        let hubs = [Hub(id: "a1", name: "home", url: "https://hub.example.com"), Hub(id: "b2", name: "work", url: "https://hub.example.com/muxway")]
        XCTAssertEqual(Hubs.decode(Hubs.encode(hubs)), hubs)
    }

    func testWhatIsBadlyShapedIsLeftOut() {
        let json = """
        [{"id":"a1","name":"home","url":"https://hub.example.com"},
         {"id":"UPPER","name":"x","url":"https://hub.example.com/2"},
         {"id":"c3","name":"has space","url":"https://hub.example.com/3"},
         {"id":"d4","name":"plain","url":"http://hub.example.com"},
         {"id":"a1","name":"twice","url":"https://hub.example.com/5"},
         {"id":"e5","name":"same-url","url":"https://hub.example.com"},
         7, "x", {"id":3}]
        """
        XCTAssertEqual(Hubs.decode(json), [Hub(id: "a1", name: "home", url: "https://hub.example.com")])
        XCTAssertEqual(Hubs.decode("not json"), [])
        XCTAssertEqual(Hubs.decode(nil), [])
        XCTAssertEqual(Hubs.decode("{}"), [])
    }

    func testLoopbackInTheClearIsADebugBuildsAlone() {
        let json = #"[{"id":"t1","name":"test","url":"http://127.0.0.1:8080"}]"#
        XCTAssertEqual(Hubs.decode(json), [])
        XCTAssertEqual(Hubs.decode(json, debug: true).map(\.url), ["http://127.0.0.1:8080"])
    }

    func testNoMoreThanTheMaximumIsKept() {
        let many = (0..<40).map { Hub(id: "h\($0)", name: "n\($0)", url: "https://hub.example.com/\($0)") }
        XCTAssertEqual(Hubs.decode(Hubs.encode(many)).count, Hubs.max)
    }

    func testADefaultNameComesFromTheHost() {
        XCTAssertEqual(Hubs.defaultName("https://hub.example.com:8443/x", taken: []), "hub-example-com")
        let taken = [Hub(id: "a", name: "hub-example-com", url: "https://hub.example.com")]
        XCTAssertEqual(Hubs.defaultName("https://hub.example.com/2", taken: taken), "hub-example-com-2")
        XCTAssertEqual(Hubs.defaultName("https://[2001:db8::1]", taken: []), "2001")
        XCTAssertEqual(Hubs.defaultName("", taken: []), "hub")
    }

    func testANewIdIsWellShapedAndFree() {
        let id = Hubs.newId([])
        XCTAssertEqual(id.count, 8)
        XCTAssertTrue(Keys.valid(Keys.make(id, "alice-laptop/work/1.0")))
    }
}
