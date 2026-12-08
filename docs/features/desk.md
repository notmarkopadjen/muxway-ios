# The desk: one view, every client

Close the browser and pick up the phone, and the panes you had open are
there, laid out as you left them. The **desk** is the hub's record of
the view: which panes are open as tiles, the focused one and the
arrangement, or the window the web's window view shows (`GET` and `PUT
/v1/desk`, the `desk` event; the core's `docs/features/desk.md` and
`docs/protocol/v1.md`). Every client writes it as the owner changes the
view, and this one opens it from the list.

```
┌─ HOME ─────────────────────────────────────
│ [▦] desk · 2 panes · row · by web
│ [?] ✳ Claude  review               QUESTION │
│ [·] zsh                               QUIET │
```

## What the phone does

- **Reads** each hub's desk with every listing and at once on the hub's
  `desk` event, with the `ETag`, so an unchanged desk costs a few bytes.
- **Shows** it as the desk row at the top of the hub's panes:
  `desk · 2 panes · row · by web`, `desk · the window
  alice-laptop/work/0`. A desk that opens nothing (`desk · empty`, or
  `desk · the list`, the web's list with nothing open) has no row, and
  neither has a hub older than desks (its read answers `404`).
- **Opens** it: a tap on the row opens the desk's panes as tiles, four
  at most, with the desk's focused pane focused and its arrangement (a
  preset, or the tree and shares of a custom one). A pane the listing
  does not carry, or one parked for later, is left out; when none is
  left the app says *The desk's panes are gone*.
- **Writes** it: half a second after the last change of the tiles, the
  focus, the arrangement or a split's shares, the view goes to the
  focused tile's hub as that hub's desk: its panes on that hub, the
  focused one, and the arrangement with its tree and shares while every
  tile is on that hub (a tree over another hub's panes would name leaves
  the hub cannot check; then the arrangement is written as a row).
  Nothing is written while the view is what the hub has or what it
  opened from, so opening a desk never writes it back. A `read_only`,
  `forbidden` or `404` answer stops the writes to that hub.

```mermaid
sequenceDiagram
    participant W as web
    participant H as hub
    participant P as phone
    W->>H: PUT /v1/desk (two tiles, focused b)
    H-->>P: GET /v1/events: {kind: desk}
    P->>H: GET /v1/desk, If-None-Match
    H-->>P: 200 the desk
    P->>P: the row: desk · 2 panes · row · by web
    Note over P: the owner taps the row: a and b as a row, b focused
    Note over P: the owner focuses a
    P->>P: 500 ms of quiet
    P->>H: PUT /v1/desk (a and b, focused a)
    H-->>P: 200
    H-->>W: desk event
```

`Desk` and `Desks` in `Packages/MuxwayProtocol` hold the desk and its
rules (`body`, `same`, `words`, the tree's shape); `Json` reads one
defensively; `AppModel` keeps each hub's desk, opens it and writes it.

## Not built yet

- **Following**: a desk another client changes while this view is open
  is shown on the row but not applied to the open tiles, as the Android
  client does within a second.
- **A window desk** is shown on its row and opens nothing: the Android
  client opens the window's panes as tiles.
- **Opening by itself**: an app started on the list does not open the
  first hub's desk by itself.

## Security considerations

- The desk names panes, never content or input. Reading it reveals
  which panes the owner has open, filtered by the hub to what the reader
  may read anyway. Writing it moves other clients' views: the hub takes
  a write from a write grant only, checks every address against the
  writer's read grants, caps the body and the rate, and audits the view
  and the count, never the panes' names.
- The phone reads a desk defensively, field by field: addresses by the
  protocol's grammar and bounded in number, the focus among the panes,
  the arrangement from the presets, a tree or shares that do not fit the
  rules (`Desks.validTree`, `validWeights`) dropped for the preset.
  A pane is opened from a desk only when it is in this token's own
  listing; addresses are never typed, sent as input or used as paths.
- A hostile client with a write grant can make the phone show a desk of
  any pane the phone's token may read, which the phone could open
  anyway, and nothing else; it opens only on the owner's tap. A hub
  used by several people with write grants shares one desk: give guests
  read-only tokens.
- Nothing is logged on the phone and nothing of the desk is stored.

Tests: `DeskTests`, `ApiTests.testTheDeskIsAskedWithTheTagWrittenWithoutTheHubsFieldsAndReadDefensively`,
`E2ETests.testS43_theDeskNeedsAWriteGrantAndNamesOnlyWhatTheWriterReads`,
`testF43_theDeskIsSharedTellsEveryClientAndCountsItsWrites`.
