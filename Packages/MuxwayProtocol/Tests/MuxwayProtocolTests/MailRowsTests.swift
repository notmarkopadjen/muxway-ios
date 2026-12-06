import XCTest
@testable import MuxwayProtocol

final class MailRowsTests: XCTestCase {
    private static func pane(_ address: String, _ id: String, hub: String = "a", mode: String = "write") -> Pane {
        Pane(host: "alice-laptop", address: address, session: "work", windowIndex: 0, window: "shell", paneIndex: 0, paneId: id, width: 80, height: 24,
             title: "", command: "bash", mode: mode, alias: "", activity: 0, attention: nil, hub: hub)
    }

    private let review = pane("alice-laptop/work/0.0", "%1")
    private let build = pane("alice-laptop/work/0.1", "%2")
    private let secret = pane("alice-laptop/work/0.2", "%3")
    private let stranger = pane("alice-laptop/work/0.3", "%4")
    private func end(_ p: Pane) -> End { End(host: p.host, address: p.address, paneId: p.paneId) }

    private var box: [Letter] {
        [
            Letter(id: 7, at: 100, actor: "reviewer", from: end(build), text: "run the tests on the branch and tell me what fails", readAt: 160, replied: true),
            Letter(id: 9, at: 300, actor: "alice", from: nil, text: "ok, go ahead"),
        ]
    }

    private var feed: [TalkEntry] {
        [
            TalkEntry(seq: 1, at: 100, actor: "reviewer", from: end(build), to: end(review), kind: "mail", bytes: 51, text: "run the tests on the branch and tell me what fails", id: 7, hub: "a"),
            TalkEntry(seq: 2, at: 120, actor: "reply", from: end(review), to: end(build), kind: "mail", bytes: 240, text: String(repeating: "x", count: 200), id: 8, replyTo: 7, hub: "a"),
            TalkEntry(seq: 3, at: 200, actor: "console", from: end(review), to: end(secret), kind: "mail", bytes: 9, text: "merge it.", id: 10, hub: "a"),
            TalkEntry(seq: 4, at: 250, actor: "alice", from: nil, to: end(build), kind: "mail", bytes: 12, text: "and the docs", id: 11, hub: "a"),
            TalkEntry(seq: 5, at: 260, actor: "alice", from: nil, to: end(stranger), kind: "mail", bytes: 5, text: "later", id: 12, hub: "a"),
            TalkEntry(seq: 6, at: 270, actor: "reviewer", from: end(review), to: end(build), kind: "text", bytes: 4, text: "make", hub: "a"),
            TalkEntry(seq: 1, at: 280, actor: "reviewer", from: end(review), to: end(build), kind: "mail", bytes: 5, text: "other", id: 1, hub: "b"),
            TalkEntry(seq: 7, at: 300, actor: "alice", from: nil, to: end(review), kind: "mail", bytes: 12, text: "ok, go ahead", id: 9, hub: "a"),
        ]
    }

    func testTheMailboxAndTheFeedMergeByTimeWithWholeTextsWhereTheTokenReadsThePartner() {
        let buildBox = [Letter(id: 8, at: 120, actor: "reply", from: end(review), text: "tests green, two warnings in the log, " + String(repeating: "y", count: 200), replyTo: 7)]
        let rows = MailRows.rows(review, box: box, feed: feed, partnerBoxes: [build.address: buildBox])
        XCTAssertEqual(["in7", "outa:2", "outa:3", "outa:4", "in9"], rows.map { $0.key })
        guard rows.count == 5 else { return }
        // The mail that came in: its sender, read and answered.
        XCTAssertEqual(false, rows[0].out)
        XCTAssertEqual(build.address, rows[0].who?.address)
        XCTAssertEqual(false, rows[0].unread)
        XCTAssertTrue(rows[0].replied)
        // The reply the pane sent, whole from the partner's mailbox, unread there, answering the first.
        XCTAssertTrue(rows[1].out)
        XCTAssertTrue(rows[1].text.hasPrefix("tests green"))
        XCTAssertFalse(rows[1].cut)
        XCTAssertEqual(true, rows[1].unread)
        XCTAssertEqual(7, rows[1].replyTo)
        // A recipient the token does not read: the feed's excerpt, cut only when there was more.
        XCTAssertEqual("merge it.", rows[2].text)
        XCTAssertFalse(rows[2].cut)
        XCTAssertNil(rows[2].unread)
        // The owner's own mail to a partner of this conversation, not to a pane outside it.
        XCTAssertTrue(rows[3].yours)
        XCTAssertEqual(build.address, rows[3].who?.address)
        XCTAssertFalse(rows.contains { $0.text == "later" })
        // The owner's mail to the pane itself: from you.
        XCTAssertNil(rows[4].who)
        XCTAssertEqual(true, rows[4].unread)
        XCTAssertFalse(rows[4].yours)
    }

    func testAnExcerptIsMarkedCutWhenTheMailWasLongerAndAnotherHubsFeedIsNotThisPanes() {
        let rows = MailRows.rows(review, box: [], feed: feed, partnerBoxes: [:])
        guard let reply = rows.first(where: { $0.key == "outa:2" }) else { return XCTFail("reply") }
        XCTAssertTrue(reply.cut)
        XCTAssertEqual(200, reply.text.utf16.count)
        XCTAssertNil(reply.unread)
        XCTAssertFalse(rows.contains { $0.key.hasPrefix("outb") })
        XCTAssertFalse(rows.contains { $0.text == "make" })
        // Nothing from the owner without a conversation to belong to.
        XCTAssertEqual(["outa:2", "outa:3", "outa:4"], rows.map { $0.key })
    }

    func testThePartnersComeNewestFirstWithoutThePaneAndSentToNamesOnlyListedOnes() {
        let rows = MailRows.rows(review, box: box, feed: feed, partnerBoxes: [:])
        XCTAssertEqual([build.address, secret.address], MailRows.partners(rows, self: review.address))
        XCTAssertEqual([build.address], MailRows.sentTo(review, box: box, feed: feed, listed: [review, build]))
        XCTAssertEqual([build.address, secret.address], MailRows.sentTo(review, box: box, feed: feed, listed: [review, build, secret]))
        var elsewhere = build
        elsewhere.hub = "b"
        XCTAssertEqual([], MailRows.sentTo(review, box: box, feed: feed, listed: [review, elsewhere]))
    }
}
