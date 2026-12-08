# The pane list

*Panes.* Every hub's hosts and the panes their owners marked, in the
hub's own order.

```
┌─ ALICE-LAPTOP ─────────────────────
│ [?] ✳ Claude  add an index      QUESTION │
│     ▌app alice-laptop/work/1.0       2m │
│ [·] zsh                            QUIET │
│ + pane
┌─ LATER ────────────────────────────
┆ [☾] build-box tail                   1h ┆
```

- A row: the lens's glyph in brackets (`?` `!` `z` `✓` waiting, `⟳`
  working, `✓` done, `·` quiet), the name (the alias, else the agent,
  else the command), what the program says of itself, the state's word
  and how long. Under it the directory's mark `▌` in the directory's
  colour with the folder, then the place. A waiting pane has its frame
  and name in the theme's `bright`. Panes that talked lately carry a
  rule in the talk hue at the leading edge and are pulled together.
  `✉ n` after the name while the pane's process has unread mail.
- **Tap** opens the pane. **`[]`** in the bar picks several (four at
  most); *open N side by side* opens them as tiles.
- **Hold** a row for the pane's menu: open beside, beside a partner,
  later, mail, rename, share.
- **Swipe left**: *Later* parks the pane. Parked panes are the *later*
  group at the end; swipe one for *Wake*.
- **`+ pane`** under a host's rows splits one more pane beside the last
  writable one. **`[+ session]`** in a host's heading starts a session,
  where the host's agent lets clients do so.
- **The desk row** (`[▦] desk · 2 panes · row · by web`) is first under
  a hub that keeps a desk: a tap opens the panes another client left
  open, arranged as they were. See [desk.md](desk.md).
- **`/`** filters by name or place. Pull down, or `<>`, lists again.
- A hub that cannot be listed says why in a line of its own; the other
  hubs go on. A host that is away says *offline*.

On iPhone Duo's inner display the list stays beside the pane view and
is the strip: see [duo.md](duo.md).

## New panes and sessions

- **`+ pane`** asks the hub for one more pane beside the last writable
  one of the host (`POST /v1/windows/{host}/{session}/{window}/panes`,
  a horizontal split) and opens it as a tile.
- **`[+ session]`**, for a host online whose agent starts sessions
  (`"sessions": true` in `GET /v1/hosts`), asks for a name in a system
  alert (`[a-z0-9_-]{1,32}`, checked here first); *Start* asks the hub
  (`POST /v1/hosts/{host}/sessions`) and opens the session's first
  pane. Not built yet: a refusal (`exists`, `read only`) is kept by the
  model but shown nowhere, so a refused split or session just does not
  appear. See the core's
  [new panes and sessions](https://github.com/notmarkopadjen/muxway/blob/main/docs/features/new-panes.md).

## Refreshing

Every hub is listed (`GET /v1/hosts`, then `GET /v1/panes`, and with
them the talk feed, the shares, the desk and the colours) when the app
comes to the front, on pull down or *Refresh*, and at once on any event:
while the app is in front it holds a long poll per hub on `GET
/v1/events?after=cursor&wait=30`, so a new notice appears within a
second. A hub whose long poll fails waits five seconds and asks again.
When the app leaves the front nothing is asked of a hub, except in the
moment after it is left and in a background refresh (see
[notifications](notifications.md)).

```mermaid
stateDiagram-v2
    [*] --> Listing: the app in front
    Listing --> Shown: hosts and panes
    Shown --> Listing: an event, pull down, or refresh
    Shown --> Shown: error line, the list kept
    Shown --> Shown: 401 (that hub's token forgotten, a notice names it)
    Shown --> Settings: 401 and no hub left
    Shown --> Away: the app left (after its grace)
    Away --> Listing: back in front
```

## Security considerations

- The list is what the hub says this token may see; the app adds
  nothing and hides nothing. A row is drawn only for a pane the hub
  listed for this token, and a control only where the listing says it
  may be used: a read-only pane has no *later*, no rename, no share, no
  `+ pane`.
- Names, commands, titles and notice texts come from a hub and are
  shown as text with control characters removed. They are never
  interpreted.
- Addresses from the listing are checked against the protocol's grammar
  and percent-encoded when they go back into a request path.
- A new pane or session is a shell started on the host. The app sends a
  direction or a name it checked against the protocol's pattern, nothing
  else; the hub's write grant and the agent's flag decide, and the
  hub's answer, not the tap, is what the app acts on.

Tests: `ModelTests.testAHubIsListedWithItsHostsAndPanes`,
`testPickedRowsOpenSideBySide`, `testLaterParksAPaneAndWakeBringsItBack`,
`GroupsTests`, `LensTests`, `ColoursTests`,
`FlowTests.testTheListShowsEveryHostAndPane`.
