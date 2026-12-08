import Foundation
import MuxwayProtocol

// Talk, mail, shares, the admin section, and writes that start outside the app.
extension AppModel {
    // MARK: the feed and mail

    func fetchTalk(_ c: Conn) async {
        guard let entries = try? await c.api.talk() else { return }
        c.talk = entries.map { e in var x = e; x.hub = c.id; return x }
    }

    public func fetchTalk() async { for c in conns { await fetchTalk(c) } }

    /// The messages were looked at: the count starts again from here.
    public func markTalkSeen() {
        talkSeen = Feed.seen(talk, seen: talkSeen)
        store.saveTalkSeen(talkSeen)
    }

    public func fetchMailbox(_ key: String) async {
        guard let c = conn(of: key) else { return }
        do {
            mailboxes[key] = try await c.api.mailbox(Keys.address(key))
            mailboxErrors[key] = nil
        } catch let e as ApiError {
            mailboxErrors[key] = e.message
            if e.code == "unauthorized" { tokenRefused(c) }
        } catch {}
    }

    /// The rows of a pane's mail sheet: its mailbox, what it sent, and its partners' side.
    public func mailRows(_ key: String) -> [MailRow] {
        guard let p = pane(key) else { return [] }
        return MailRows.rows(p, box: mailboxes[key] ?? [], feed: talk, partnerBoxes: mailboxes)
    }

    /// A mail to a pane's process, from the owner (no origin).
    public func mail(_ key: String, text: String, done: @escaping () -> Void) {
        guard let c = conn(of: key), let p = pane(key), p.writable else { mailError = ApiError.messageFor(403, "read_only"); return }
        let clean = Input.screen(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.utf16.count <= MailRows.maxText else { mailError = clean.isEmpty ? "Nothing to send" : ApiError.messageFor(413, "too_large"); return }
        guard !mailing else { return }
        mailing = true
        mailError = nil
        Task { [weak self] in
            guard let self else { return }
            defer { self.mailing = false }
            do {
                _ = try await c.api.mail(p.address, text: clean)
                await self.fetchMailbox(key)
                await self.fetchTalk(c)
                done()
            } catch let e as ApiError {
                self.mailError = e.message
                if e.code == "unauthorized" { self.tokenRefused(c) }
            } catch {}
        }
    }

    // MARK: shares

    func fetchShares(_ c: Conn) async {
        do {
            c.shares = try await c.api.shares()
            c.sharing = true
        } catch let e as ApiError {
            // A hub older than shares: the entry is hidden.
            if e.code == "not_found" { c.sharing = false }
        } catch {}
    }

    public func fetchShares(_ hub: String) async { if let c = conn(hub) { await fetchShares(c) } }

    public func shares(of key: String) -> [Share] {
        guard let c = conn(of: key), let p = pane(key) else { return [] }
        return Shares.of(c.shares, pane: p)
    }

    /// A read-only link to a pane, with a password and a lifetime; `made` gets it once.
    public func share(_ key: String, ttl: Int, password: String, made: @escaping (Share) -> Void) {
        guard let c = conn(of: key), let p = pane(key), p.writable else { shareError = ApiError.messageFor(403, "read_only"); return }
        guard (Shares.minTtl...Shares.maxTtl).contains(ttl), Shares.validPassword(password) else {
            shareError = "A password is 8 to 64 characters"
            return
        }
        guard !shareBusy else { return }
        shareBusy = true
        shareError = nil
        Task { [weak self] in
            guard let self else { return }
            defer { self.shareBusy = false }
            do {
                let s = try await c.api.share(p.address, ttl: ttl, password: password)
                await self.fetchShares(c)
                await self.list(c)
                made(s)
            } catch let e as ApiError {
                self.shareError = e.message
                if e.code == "unauthorized" { self.tokenRefused(c) }
            } catch {}
        }
    }

    public func revokeShare(_ key: String, id: String) {
        guard let c = conn(of: key) else { return }
        Task { [weak self] in
            do { try await c.api.revokeShare(id) } catch let e as ApiError { self?.shareError = e.message } catch {}
            await self?.fetchShares(c)
            await self?.list(c)
        }
    }

    // MARK: admin

    public var adminHubs: [Conn] { conns.filter(\.admin) }

    public func refreshAdmin(_ c: Conn) {
        Task { [weak self] in
            do {
                c.log = try await c.api.adminLog()
                c.clients = try await c.api.adminClients()
                c.adminError = nil
            } catch let e as ApiError {
                c.adminError = e.message
                if e.code == "unauthorized" { self?.tokenRefused(c) }
            } catch {}
        }
    }

    public func endSession(_ c: Conn, id: String) {
        Task { [weak self] in
            do { try await c.api.endSession(id) } catch let e as ApiError { c.adminError = e.message } catch {}
            self?.refreshAdmin(c)
        }
    }

    // MARK: writes that start outside the app

    /// A notification's action, a widget or a link asks to answer a question. The hubs are
    /// listed again first, and nothing leaves the phone unless the pane is still listed, still
    /// writable and still offers the choice. Returns the words for the owner.
    public func answerFromOutside(_ key: String, choice: String) async -> String {
        guard Keys.valid(key), Input.isChoice(choice), let c = conn(of: key) else { return Outside.gone }
        await list(c)
        switch Outside.mayAnswer(panes, key: key, choice: choice) {
        case .failure(let why):
            return why.words
        case .success(let p):
            do {
                try await c.api.answer(p.address, choice: choice)
                await list(c)
                return "Answered \(choice)"
            } catch let e as ApiError {
                if e.code == "unauthorized" { tokenRefused(c) }
                return e.message
            } catch {
                return ApiError.messageFor(0, "offline")
            }
        }
    }
}

/// The check every write that starts outside the app passes before a request is made.
public enum Outside {
    public static let gone = "Nothing waits there any more"

    public enum Refusal: Error, Equatable, Sendable {
        case unlisted, readOnly, notOffered

        public var words: String {
            switch self {
            case .unlisted, .notOffered: return Outside.gone
            case .readOnly: return ApiError.messageFor(403, "read_only")
            }
        }
    }

    /// The pane to answer, when `key` is listed, writable and its question offers `choice`.
    public static func mayAnswer(_ panes: [Pane], key: String, choice: String) -> Result<Pane, Refusal> {
        guard let p = panes.first(where: { $0.key == key }) else { return .failure(.unlisted) }
        guard p.writable else { return .failure(.readOnly) }
        guard let a = p.attention, a.kind == "question", a.choices.contains(choice) else { return .failure(.notOffered) }
        return .success(p)
    }
}
