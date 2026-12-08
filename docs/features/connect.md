# Connecting to a hub

*Settings.* It holds the **hubs** the phone knows, the form that adds
or changes one, the preferences, the watch's switches and, for an admin
token, the [admin page](admin.md). With no hub the app opens on it.

## Several hubs

A hub gathers hosts; a person with a hub at home and one at work has two
addresses and two tokens. The app keeps a list of hubs, each with its
own token in the Keychain, and talks to **all of them at once**: the
pane list shows every hub's panes, each hub under its own heading, and
panes of two hubs open side by side. A hub without a token says so and
is listed nowhere until it gets one.

```
─ hubs ──────────────────────────────────────
home                               CONNECTED
https://hub.example.com
work                                   ERROR
https://work.example.com
! No connection
lab                                 NO TOKEN
https://lab.example.com
[+ hub] [scan a code]
```

The hub form, a system sheet:

| Field | Meaning |
|---|---|
| address | The hub's URL (`hub.example.com`). `https://` is assumed when the scheme is missing. |
| name | Optional: `a-z`, `0-9`, `-`, up to 32; made from the host when left empty (`hub-example-com`). |
| token | A secure field, pasted once, then kept in the Keychain under the hub's own id and never shown again. Left empty on an existing hub, the stored token is kept. |

Inside the app a pane is known by its **key**, `<hub id>:<address>`, so
two hubs' panes never collide and every request goes to the hub the
pane came from with the address that hub knows. The key never reaches a
hub. A link or a watch row with a bare address means the first hub.

## Using it

- **`[+ hub]`** (or *Add a hub* in the bar) opens the form. *Save* checks the
  address, the name and the token, stores the token and lists the hub's
  panes.
- **`[scan a code]`** (or *Scan a connect code* in the bar) opens the system's scanner for
  the connect code (below). Only a `muxway://connect?hub=…&token=…` code
  ends the scan; any other code is looked past.
- **A connect link** opened on the phone (`muxway://connect?…`) does the
  same as the scan.
- A tap on a hub opens its form again: rename it, paste another token,
  or *Remove this hub*, which asks first and forgets its token. A new
  address needs a new token: a token goes with the hub it was made for.

```mermaid
flowchart TD
    S[Save] --> U{address, name and token well formed?}
    U -- no --> E1[a line under the form]
    U -- yes --> T{token pasted?}
    T -- yes --> V["Vault: one Keychain item under the hub's id"]
    T -- no, one stored for the hub --> W
    T -- no, none --> E2[Paste or scan a token]
    V --> W["a connection for the hub, its listing and events join the others"]
    W --> P[Panes: every hub]
    R[Remove this hub] --> D["the item deleted, its panes leave the list"]
```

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
        A->>A: a notice names the hub, Settings when no hub is left
    end
```

A hub that refuses its token has that token forgotten, and a notice
says which hub; the other hubs stay listed. Only with no hub left does
the app open on *Settings*.

## Preferences

| Setting | Meaning |
|---|---|
| theme | `amber` (the default), `green`, `paper` (dark on light). See [look](look.md). |
| text | The pane text's size in points at the system's default text size, 6 to 24; it follows Dynamic Type. |
| effects | The tube warming up. On by default. |
| reflow | In a tile this phone does not size, re-cut long rows to the tile instead of scaling the pane's width. Off by default. |
| read every | Seconds between reads of an open pane, 1 to 60; 2 by default. |
| lines kept | Lines fetched per read, 10 to 2000; 200 by default. |
| names, suggest | The shell helper's switches. Kept, and read by nothing yet: see [shell helper](shell-helper.md). |
| forget the sent lines | Empties the lines sent to shells from this phone, which the command row offers again. Removing a hub does not. |
| notify when a pane waits | Local notifications while the app is open and for the moment after it is left. On by default. See [notifications](notifications.md). |
| show the pane's text in a notification | What the pane said, not only its kind and name, in a notification and on the watch's board. Off by default. |
| cover the app in the app switcher | The app's snapshot in the switcher shows nothing of the panes. Off by default. iOS cannot refuse a screenshot, so there is no switch for that. |
| the watch may answer and type | Off by default: the watch only reads. See [the watch](watch.md). |
| ask Claude for brief answers from the watch | A line the watch sends to a Claude Code pane asks for a brief answer, on a host that takes the word. On by default. |

*help: gestures and keys* opens every gesture and key of the list, the
strip, the tiles and the deck on one page.

## The connect code

Typing a token on a phone is error-prone, so the hub's owner can show it
as a QR code instead. The hub's web admin page shows one with every
token it creates; the Android repository's `scripts/connect-qr.py`
draws the same in a terminal:

```sh
muxway hub token create --name phone --read 'alice-laptop/*' \
    | scripts/connect-qr.py https://hub.example.com
```

The code holds

```
muxway://connect?hub=https://hub.example.com&token=mxt_…
```

with the values percent-encoded; unknown fields are ignored. In the
app, **`[scan a code]`** opens VisionKit's data scanner, which asks for
the camera and decodes on the device. The first connect code seen goes
through exactly the checks a typed address and token go through, and is
stored as a new hub named from its host, or as the token of the hub
already listed under that address. When that hub has a token already,
the app asks: replace it, or keep the one it has. A device whose camera
cannot scan says so and points to the form and the link.

## URL rules

- `https` is required.
- `http` is accepted only to `localhost`, `127.0.0.1` and `[::1]`, and
  only in a debug build: that is how a simulator reaches a test hub. A
  release build takes `https` alone, and the app has no App Transport
  Security exception.
- No user name, query or fragment in the URL.

## Security considerations

- A token can type into a shell. It is one Keychain item per hub:
  readable while the device is unlocked, on this device only, never
  synchronised (`Vault` in `Packages/MuxwayShared`). It is never in the
  preferences, a file, a log, a widget, the watch or a notification,
  and never shown after saving. The list of hubs in the preferences
  holds names and addresses only, each address checked by the same rules
  as a typed one when it is read back. Anyone who can unlock the phone
  and open the app can use it, so: a token per phone, scoped to the
  panes it needs, read-only unless typing is the point, revoked when the
  phone is lost.
- `HubUrl` refuses everything but `https`, as above.
- No redirect is followed, so nothing in between can carry the token to
  another host. No cookie is kept and nothing is cached on disk.
- A refused token (`401`: wrong, expired or revoked) is final: it is
  deleted at once and never sent again, since each retry would count
  toward the hub's lockout of the phone's network.
- A connect code is the token: whoever photographs the screen has it,
  as with the printed token. A scanned or opened payload is untrusted
  input: only `muxway://connect?` is accepted, percent-decoding rejects
  broken escapes and invalid UTF-8, and hub and token pass the same
  rules as typed ones, so a code cannot point the app at a plain-`http`
  hub on the internet. A link can be fired by any app or web page; it
  never replaces a stored token without asking. The camera is used in
  the scanner only; frames stay in VisionKit and are dropped.
- iOS asks before an app may reach the local network; a refusal reads
  as *No connection*.

Tests: `HubUrlTests`, `SetupTests`, `ConnectQrTests`, `HubsTests`,
`ModelTests` (the code that asks, the refused token, the token never in
the preferences), `VaultTests` (the Keychain item's attributes),
`FlowTests.testConnectingByTheForm`, `testARefusedTokenIsForgottenAndSaidSo`.
