# Architecture

The iOS client speaks [protocol v1](https://github.com/notmarkopadjen/muxway/blob/main/docs/protocol/v1.md)
of the muxway hub, JSON mode, and nothing else. Swift, SwiftUI, minimum
iOS 27.1 and watchOS 27, iPhone only. No third-party code is linked.

## Packages and targets

```mermaid
flowchart LR
    subgraph P["Packages/MuxwayProtocol (Foundation only, builds on Linux)"]
        subgraph MP[MuxwayProtocol]
            A[Api, Transport, Json, Models, HubUrl, Hubs, Setup]
            L[Lens, ClaudeLens, Board, Inbox, Feed, MailRows, Groups, Colours]
            T[Tiles, WindowLayout, TileLayout, Follow, Desk, Beside, AddMenu, Chords]
            I[Input, Keyboard, Ansi, Links, Names, Complete, Files, Shares]
            G[WatchGate, WriteLimit, Wire, Speech, Glance, ThemeTokens]
        end
        subgraph MC[MuxwayClient]
            M[AppModel, PaneState, Conn]
            R[TileFit, Arrangement, Notices, Outside, Asked, SettingsStore]
            F[FixtureHub]
        end
        MC --> MP
    end
    subgraph S["Packages/MuxwayShared (Apple frameworks, no UI)"]
        V[Vault: Keychain]
    end
    subgraph APP["Muxway: the iPhone app"]
        UI[BarsRoot, sections, PaneScreen, Deck, sheets]
        N[Notifier]
        WB[WatchBridge]
        GB[WidgetBridge]
        SI[Intents: Siri and Shortcuts]
    end
    subgraph PW["MuxwayWidgets: the iPhone's widgets"]
        PV[Home Screen, Lock Screen, StandBy]
    end
    subgraph W["MuxwayWatch + MuxwayWatchWidgets"]
        WM[WatchModel, board list, pane, reply menu]
        WW[complications, Smart Stack widget]
    end
    APP --> MC
    APP --> S
    W --> MP
    PW --> MP
    GB -- "app group: the board, no token" --> PV
    WM -- "WatchConnectivity: asks, answers" --> WB
    MP -- "HTTPS, Authorization: Bearer" --> H[(hub)]
    V --> K[(Keychain)]
```

- **MuxwayProtocol** is the Android client's `protocol` module in Swift,
  ported with its tests case for case: every rule that is not a pixel.
  `Api` makes one request per call through `Transport`, whose one real
  implementation is `URLSessionTransport`: no redirect followed, no
  cookie, no cache, bodies capped. `Json` reads a hub's answers
  defensively. New here: `TileLayout` (the fold), `Hubs`, `ThemeTokens`.
- **MuxwayClient** is the app's one model (`AppModel`, `@Observable`):
  the hubs, what each listed, the pane view, and every call to a hub.
  It imports Foundation and Observation only, so it is built and tested
  on Linux, against the fixture hub and (through `Api`) a real one. The
  plan had the model inside the app target; it sits here so that most
  of the app's behaviour is tested without a Mac.
- **MuxwayShared** holds what Linux cannot build and several targets
  share: the Keychain vault.
- **The app** is SwiftUI over the model: the bars it draws itself
  ([look.md](features/look.md)), four sections, the pane view. `Notifier`
  turns the model's waiting panes into local notifications; `WatchBridge`
  answers the watch; `WidgetBridge` saves the board for the widgets
  ([widget.md](features/widget.md)); `Intents` are the four actions Siri
  and Shortcuts may call ([siri.md](features/siri.md)).
- **The iPhone's widgets** are an extension that links the protocol
  package alone, holds no token and makes no request. `App/Shared` holds
  what it shares with the app and the watch's widgets: the board store
  and the glanceable views.
- **The watch app** holds no token ([watch.md](features/watch.md)).
- **The Xcode project** is generated from `project.yml` by XcodeGen and
  never committed. Bundle identifiers are placeholders
  (`com.example.muxway`); the owner's own go into `Config/Local.xcconfig`,
  which is ignored.

## Screens

```mermaid
stateDiagram-v2
    [*] --> Settings: no hub with a token
    [*] --> Panes: a hub with a token
    Settings --> Panes: save a hub
    state Panes {
        [*] --> List
        List --> View: tap a pane, open several, the desk row
        View --> List: back, the edge swipe
    }
    Panes --> Inbox: the section bar
    Inbox --> Panes: open a pane
    Panes --> Mail: the section bar
    Mail --> Panes: open an entry's panes
    Panes --> Settings: the section bar, or a refused token with no hub left
```

In regular width (iPhone Duo's inner display) *List* and *View* are side
by side: see [duo.md](features/duo.md).

See [features/connect.md](features/connect.md),
[features/panes.md](features/panes.md),
[features/pane-view.md](features/pane-view.md),
[features/inbox.md](features/inbox.md) and
[features/mail.md](features/mail.md).

## Flows

### Reading and typing

```mermaid
sequenceDiagram
    participant V as PaneScreen
    participant M as AppModel
    participant H as hub
    loop every N seconds while the app is in front and a tile shows
        M->>H: GET /v1/panes/{address}?lines=N&ansi=1, If-None-Match
        H-->>M: 200 pane + content, or 304
        M-->>V: PaneState: content, updated, error
    end
    V->>M: type(key, text, enter)
    M->>H: POST .../input?read=1 {"text": ...}
    M->>H: POST .../input?read=1 {"key": "Enter"}
    H-->>M: 200: the pane's next frame
    M-->>V: PaneState
```

### The pane list and notifications

```mermaid
sequenceDiagram
    participant L as Panes, Inbox
    participant M as AppModel
    participant N as Notifier
    participant H as hub
    L->>M: start (the app in front)
    M->>H: GET /v1/hosts, GET /v1/panes
    H-->>M: hosts, panes with mode and attention
    M->>H: GET /v1/talk, /v1/shares, /v1/desk, /v1/colours
    M->>N: listed: the waiting panes
    N->>N: Notices.plan: post what is new, take away what no longer waits
    loop per hub, while the app is in front or in its grace
        M->>H: GET /v1/events?after=cursor&wait=30
        H-->>M: events (or none after 30 s), next
        M->>M: any event: list that hub again
    end
```

The moment after the app is left, and iOS's background refresh, are in
[features/notifications.md](features/notifications.md).

### The watch

```mermaid
sequenceDiagram
    participant W as watch app
    participant B as WatchBridge (iPhone)
    participant G as WatchGate
    participant H as hub
    B->>W: application context: the board (after every listing)
    W->>B: /board, /pane/read, /pane/key, /pane/text, /pane/answer, /pane/later (WatchConnectivity)
    B->>G: allowed? listed? writable? whitelisted? under the limit? seen before?
    G->>H: GET the pane, POST input, POST answer, POST later
    B-->>W: board, /pane/tail, /pane/done
    W->>B: /open (phone, in the reply menu)
    B->>B: openLink muxway://open?pane=key: grammar, listed? then the pane view
```

See [features/watch.md](features/watch.md).

## Protocol features used

Everything the app asks of a hub, as
`Packages/MuxwayProtocol/Sources/MuxwayProtocol/Api.swift` sends it. The
core's `docs/protocol/v1.md` is the specification; this table is the
client's side of it.

| Feature | Request | Used by |
|---|---|---|
| hosts and panes | `GET /v1/hosts`, `GET /v1/panes`; a host's `sessions`, `close`, `keys`, `rename`, `later`, `mail` and `brief` flags decide what the UI offers; a pane's `alias` is its name first, its `cwd` the folder, its `talk` partners draw the groups and its `mail` the `✉ n` count; its `pane_id` is what a tile knows its pane by, so a tile follows the pane when the host renumbers it and closes when the listing lacks it (`Follow`) | the list, the strip, tiles, the inbox, notifications, the watch |
| reading a pane | `GET /v1/panes/{address}?lines=N&ansi=1` with `If-None-Match`; `304` when unchanged; colour kept, every other escape dropped; an answer whose `pane_id` is not the tile's is not drawn, and a `404` or such a stranger has the hub listed again (once per two seconds) | the pane view, the watch's tail |
| typing | `POST /v1/panes/{address}/input` with `{"text"}` (control characters removed, 4096 bytes at most), with `?read=1&lines=N&ansi=1` so a `200` is the view's next frame at once | the line, the command row, the watch |
| keys | the same with `{"key"}`; the grammar where the host says `keys: 2`, the plain names elsewhere | the key row, a hardware keyboard, the watch |
| mouse | the same with `{"mouse": {button, x, y}}`, only to a writable pane whose listing says `mouse: true`: a left click, or wheel notches (`wheelup`, `wheeldown`) with a `count` of 2 to 50, one request in flight per pane and the notches behind it gathered (`WheelQueue`); a hub that answers `bad_input` to a `count` gets one notch per request for the rest of the session (`Wheel.deliver`) | a tap on a tile; a vertical drag on its body |
| size | `POST /v1/panes/{address}/resize` with `{cols, rows}`, `scope: window` with `zoom` or with a `layout` naming the window's panes (`WindowLayout`); `{"fit": "auto"}` gives a window back on request; input and resizes carry `client`, the device's label (`Label`), and the listing's `sized_by` names who holds a window's size (`Held`) | tiles, *Give the size back* |
| split, new session, close | `POST /v1/windows/{host}/{session}/{window}/panes`, `POST /v1/hosts/{host}/sessions`, `POST /v1/panes/{address}/close`, where the host allows them | the list, the add menu, the pane view |
| naming a pane | `POST /v1/panes/{address}/alias` with `{"alias"}` (`[a-z0-9-]{0,32}`, empty clears) | the name sheet |
| later | `POST /v1/panes/{address}/later` with `{"later": true}` or `false` | the list's swipe, the menu, the inbox, a tile's header, the watch |
| events | `GET /v1/events?after=cursor&wait=30&limit=50`, a long poll per hub | the list, the lens, notifications |
| answers | `POST /v1/panes/{address}/answer` with `{"choice"}`, one of the choices the listing's `attention` carries | the inbox, a tile's header, a notification's actions, the watch |
| mail | `GET /v1/panes/{address}/mail` every five seconds while the pane's sheet is open; `POST` the same with `{"text"}` alone (1 to 4000 characters, no origin) | the mail sheet |
| talk | `GET /v1/talk?limit=100`, with each listing and every five seconds while *Mail* is in front; `Feed` merges, names and counts it | the *Mail* section and its count |
| shares | `GET /v1/shares` (a `404` hides the entry), with the listing until answered and every ten seconds while the sheet is open; `POST /v1/panes/{address}/shares` with `{"ttl", "password"}`; `DELETE /v1/shares/{id}` | the share sheet, a tile's `⇗ n` |
| desk | `GET /v1/desk` with `If-None-Match`, with every listing and at once on a `desk` event; `PUT /v1/desk` half a second after a change of the view, unless the hub has it | the desk row, the pane view |
| colours | `GET /v1/colours` with `If-None-Match`, with the listing of a hub where the token writes a pane; a `404` is not asked again | the directory's mark `▌` |
| admin | `GET /v1/me` once per hub, `GET /v1/admin/log?limit=200`, `GET /v1/admin/overview`, `DELETE /v1/admin/sessions/{id}` | the admin page |

**Ported and tested, called by no screen yet**: `GET /v1/inbox` (the
inbox is the listing's own), files other
than sending one (`GET /v1/panes/{address}/files`, `…/files/{name}`;
`POST …/files` is the deck's *Send a file*), previews
(`…/preview?path=`), `…/dir`, git changes and diffs (`…/git`,
`…/git/diff?path=`), transcription (`GET`/`POST /v1/transcribe`; the
app asks once whether a hub has a transcriber).

Not used: `/v1/auth/*` (the token is pasted or scanned, never exchanged
for a cookie), `/v1/hosts/{host}/tree`, `GET /v1/windows/...`, and the
admin calls that mint or revoke tokens and users.

## Security

- The token is one Keychain item per hub, this device only, never
  synchronised; nothing of it is in preferences, logs, notifications,
  widgets or the watch.
- `Authorization: Bearer` on every request, never a URL parameter.
  Nothing is logged: the app has no logging of requests, tokens or pane
  content at all.
- `https` only; plain `http` to loopback in a debug build only. No
  redirect followed, no cookie, no cache on disk.
- Bodies are read up to 2 MiB; JSON that does not fit the protocol is
  *The hub's answer made no sense*, never a crash. Pane content keeps
  only colour sequences and the links a program names.
- Typed text loses control characters and is capped at 4096 bytes; keys
  come from the protocol's grammar. A read-only pane has no input.
- Every write that starts outside the app (a notification's action, the
  watch, a link) is checked against a fresh listing first.
- A `401` deletes the token and is never retried.
- Dependencies: none linked. The app uses Apple's frameworks only
  (SwiftUI, Foundation, Security for the Keychain, VisionKit for the
  connect code's scanner, Core Image for a share's QR code,
  UserNotifications, BackgroundTasks, WatchConnectivity, WidgetKit);
  JSON is read with Foundation's own decoder into a small value type of
  the package's (`WireValue`). The build tools (XcodeGen,
  pinned by commit) and the bundled font are in
  [THIRD_PARTY.md](../THIRD_PARTY.md).
