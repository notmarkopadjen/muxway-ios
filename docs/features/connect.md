# Connecting to a hub

*Settings → Hubs.* The app keeps a list of hubs, each with a name, an
address and a token, and uses all of them at once. With no hub it opens
on this section.

## Using it

- **`[+ hub]`** opens the form: the hub's address (`hub.example.com`;
  `https://` is assumed), an optional name (`a-z`, `0-9`, `-`; one is
  made from the host when left empty) and the token, pasted into a
  secure field. *Save* stores the token and lists the hub's panes.
- **`[scan a code]`** opens the system's scanner for the connect code
  the hub's owner page or `muxway hub token create` draws. Only a
  `muxway://connect?hub=…&token=…` code ends the scan.
- **A connect link** opened on the phone (`muxway://connect?…`) does the
  same as the scan.
- A tap on a hub opens its form again: rename it, paste another token,
  or *Remove this hub*, which forgets its token.

```mermaid
sequenceDiagram
    participant C as Camera / link / form
    participant A as App
    participant K as Keychain
    participant H as Hub
    C->>A: address and token
    A->>A: Setup.parse (a code): only this scheme, strict percent-decoding
    A->>A: HubUrl.check: https, no user, query or fragment
    alt the hub is listed with a token
        A->>A: ask: replace it, or keep it
    end
    A->>K: store under the hub's id (this device only)
    A->>H: GET /v1/hosts, GET /v1/panes, Authorization: Bearer
    alt 200
        H-->>A: hosts and panes
    else 401
        A->>K: delete that hub's token
        A->>A: Settings, saying which hub refused
    end
```

## Security

- The token is one Keychain item per hub: readable while the device is
  unlocked, on this device only, never synchronised (`Vault` in
  `Packages/MuxwayShared`). It is never in the preferences, a file, a
  log, a widget or a notification, and never shown after saving.
- `HubUrl` refuses everything but `https`. Plain `http` is accepted only
  to this device's own loopback and only in a debug build, which is how
  a simulator reaches a test hub; a release build has no such door.
- No redirect is followed, so nothing in between can carry the token to
  another host. No cookie is kept and nothing is cached on disk.
- A refused token (`401`) is deleted at once and never sent again: each
  retry would count toward the hub's lockout for the network.
- A link can be fired by any app or web page. It is parsed strictly and
  never replaces a stored token without asking.
- iOS asks before an app may reach the local network; a refusal reads
  as *No connection*.

Tests: `HubUrlTests`, `SetupTests`, `ConnectQrTests`, `HubsTests`,
`ModelTests` (the code that asks, the refused token, the token never in
the preferences), `VaultTests` (the Keychain item's attributes),
`FlowTests.testConnectingByTheForm`, `testARefusedTokenIsForgottenAndSaidSo`.
