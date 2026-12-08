# The admin section

A token with the hub's **admin grant** (`muxway hub token create
--admin`) gets an admin page for that hub in *Settings*. Any other
token never sees it: the app asks `GET /v1/me` once per hub, with its
first listing, and offers the page only when the hub says `"admin":
true`.

```mermaid
sequenceDiagram
    participant S as Settings
    participant M as AppModel
    participant H as hub
    M->>H: GET /v1/me (with the first listing)
    H-->>M: {"admin": true}
    M-->>S: [admin · home] under more
    S->>M: open, pull down, or the refresh cell
    M->>H: GET /v1/admin/log?limit=200
    M->>H: GET /v1/admin/overview
    H-->>M: log lines, clients
    S->>M: [end] (a browser session)
    M->>H: DELETE /v1/admin/sessions/{id}
    H-->>M: 204
    M->>M: refresh
```

```
─ clients ─────────────────────────────────────
alice@example.com · web                   [end]
web · seen 1m
phone · bearer
muxway-ios · seen 2s
─ log ─────────────────────────────────────────
INFO signed in addr=198.51.100.7 method=token
WARN admin refused path=/v1/admin/overview
```

## Using it

- *Settings → more → `[admin · <hub>]`*: one entry per hub whose token
  is an admin's.
- **clients**: browser sessions and bearer clients, by the user's
  address or the token's name, with the kind, the client's label and
  when it was last seen. **`[end]`** ends a browser session; a bearer
  client is ended by revoking its token on the web or with the CLI.
- **log**: the hub's last 200 log lines, the newest first, warnings in
  the alert colour.
- Pull down, or *Refresh* in the bar, loads both again. Back (`<`, or the
  swipe from the leading edge) returns to *Settings*.

The phone has the read side only. Minting a token means typing grant
patterns, and a wrong address list shuts the owner out; both stay on
the web client's admin page and the hub's CLI (`docs/ui-guideline.md`
§3 in the core repository). The hub's side, the endpoints and their
security are in the core's `docs/features/admin.md`.

## Security considerations

- The admin token is a key to the whole hub; the core's docs advise a
  short-lived one. It is kept in the Keychain like any other token and
  never shown.
- The page is offered only when the hub says the token is an admin's,
  and the hub refuses the calls to any other token whatever the app
  shows.
- What the page shows is the hub's log as the hub writes it: addresses,
  ids, results; never a token, a cookie or a pane's content. Log lines
  and client labels are cleaned of control characters before they are
  drawn.
- A session id is checked against `[A-Za-z0-9_-]{1,16}` before it goes
  into a path (`Api.endSession`).
- Nothing of the log is kept after the page is left, and nothing is
  logged on the phone.

Tests: `JsonTests.testAdminLogAndClientsAreReadAndCleaned`,
`E2ETests.testF20_anAdminReadsTheLogAndEndsASessionAndNoOneElseDoes`.
