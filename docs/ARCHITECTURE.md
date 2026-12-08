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
            G[WatchGate, Wire, Speech, ThemeTokens]
        end
        subgraph MC[MuxwayClient]
            M[AppModel, PaneState, Conn]
            R[TileFit, Arrangement, Notices, Outside, SettingsStore]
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
    end
    subgraph W["MuxwayWatch + MuxwayWatchWidgets"]
        WM[WatchModel, board list, pane, reply menu]
        WW[complications, Smart Stack widget]
    end
    APP --> MC
    APP --> S
    W --> MP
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
  answers the watch.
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

## Reading and typing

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

The list is kept current by a long poll per hub (`GET
/v1/events?after=cursor&wait=30`): any event lists that hub again.

## Protocol features used

As the Android client's table, through the same calls: hosts and panes,
reading with `ETag`, typing with `read=1`, keys, the mouse's click,
resize with window scope, zoom and layouts, split, new session, close,
alias, later, events, answers, the talk feed, mail, shares, the desk,
colours, and the admin calls. **Ported and tested but not called by any
screen yet**: the wheel's notch counts, files and previews, `dir`, git
changes and diffs, transcription.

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
