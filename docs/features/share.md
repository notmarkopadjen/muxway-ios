# Share: one pane, read only, by a link and a password

Someone should see what an agent is doing in a pane, for a while,
without a token: a reviewer, a colleague on a call. A **share** is a
link and a password, sent apart, that open one pane's screen in a
browser, read only, at the size the owner's clients gave it (see the
core's [share](https://github.com/notmarkopadjen/muxway/blob/main/docs/features/share.md)).
The phone makes shares and revokes them; observing is the web's, since
the link is a web page. Parity with the core's web client
(`docs/ui-guideline.md` §1.6 *share the pane read-only*), less what is
listed under *Not built yet*.

## The share sheet

```
┌─ Share ────────────────────────────── Close ┐
│ [ 1 h ][ 24 h ][ 7 d ]                       │
│ k7mv-3qzp-wd8n                               │
│ Share review read-only                       │
│ A read-only view of this one pane, for a     │
│ browser. 8 to 64 characters.                 │
│ LIVE SHARES                                  │
│ until Nov 5, 10:12                  Revoke   │
│ 1 watching                                   │
└──────────────────────────────────────────────┘
```

- **Opening it.** *Share* in the pane's menu (a row, a tab or a tile's
  header held), for a writable pane on a hub that keeps shares. A hub
  older than shares (a `404` to `GET /v1/shares`, asked with the
  listing until it answers) has no entry. While the pane has live shares
  made by this token, a tile's header carries `⇗ n`.
- **The form.** A lifetime (`1 h`, the default, `24 h`, `7 d`), a
  password filled with one the phone made (`xxxx-xxxx-xxxx` from
  `a-z2-7`, 60 bits, editable, 8 to 64 printable characters), and
  *Share … read-only*: `POST /v1/panes/{address}/shares` with `{"ttl",
  "password"}`.
- **Once.** The answer replaces the form under *Shown once*: the link
  as a QR code, the link and the password as selectable text, *Send the
  link* through the system's share sheet, and when the share ends. The
  code and the sent link hold the link alone, so a picture that leaks
  opens nothing by itself; send the password another way. *Close*
  forgets the share: the hub has only its hash, and the password is
  nowhere on the phone.
- **The shares.** The pane's live shares (`GET /v1/shares`, filtered by
  host and pane id so they follow the pane when it moves), each with
  when it ends, how many watch, and *Revoke* (`DELETE /v1/shares/{id}`,
  which ends every observer's session). Asked again every ten seconds
  while the sheet is open.

```mermaid
sequenceDiagram
    participant O as owner (phone)
    participant M as AppModel
    participant H as hub
    O->>O: hold the row, Share
    M->>H: GET /v1/shares
    H-->>M: 200, the token's live shares
    O->>O: the sheet: the form with a suggested password, 1 h
    O->>M: share(key, 3600, password)
    M->>M: lifetime and password within the hub's limits?
    M->>H: POST /v1/panes/alice-laptop/work/0.0/shares {"ttl": 3600, "password": "…"}
    H-->>M: 201 {"share": {"id", "url", "password", "expires", …}}
    M->>H: GET /v1/shares, GET /v1/hosts, GET /v1/panes
    O->>O: the link, the password once, the code, send, close
    O->>M: Revoke
    M->>H: DELETE /v1/shares/{id}
    H-->>M: 204
```

The observer opens the link in a browser, gives the password, and sees
the pane's screen at the size the host has; the phone relays nothing
over a share. A share ends when its lifetime is up, when the owner or an
admin revokes it, when the sharer's token is revoked, when the pane has
been gone from its host for a while, or after too many wrong passwords.

## Not built yet

Against the Android client: no *copy* buttons (the link and the password
are selectable text instead), and the code cannot be shared or saved as
an image.

## Security considerations

- **What a share gives.** With the link and the password: one pane's
  screen, read only, for at most seven days, which a writer could pipe
  anywhere already; so the write grant on a writable pane is the grant
  to share, checked by the hub on every call. A reader gets
  `403 read_only`, and the phone offers *Share* only where the listing
  says the pane is writable. The hub caps a token's live shares and
  burns a share after too many wrong passwords.
- **The password** is made on the phone from the system's random
  generator, or typed; it is sent once in the create body under the same
  TLS as the token, held in the sheet's state while the made share
  shows, and nowhere after *Close*: not in the preferences, not in the
  Keychain, not in a log. Selecting and copying it, or sending the link
  to another app, is the owner's own act, as on the web.
- **The link** carries the share's id, which opens nothing without the
  password; the code and the sent link carry the link alone.
- **Input across the boundary.** The lifetime and the password are
  checked for range, length and printable characters before anything
  leaves the phone, in the model and again in `Api`; the hub checks
  again. The answer's link is kept only as printable text of bounded
  length, and a share's id only in the protocol's alphabet before it
  goes into a `DELETE` path.
- **Logging.** Nothing is logged on the phone. The hub logs a share's
  creation and revocation by a handle, never the id or the password.
- **No dependency**: the QR code is drawn by Core Image's own generator.

Tests: `SharesTests`,
`ApiTests.testAShareIsMadeListedAndRevokedWithTheHubsChecksRepeatedHere`,
`E2ETests.testS36_sharingNeedsAWriteGrantAndSaneInput`,
`testS36b_aReadOnlyPaneIsNotSharedEvenWithAWriteGrant`,
`testF37_aShareIsMadeOnceCountedForTheSharerAloneOpenedWithItsPasswordAndRevoked`.
