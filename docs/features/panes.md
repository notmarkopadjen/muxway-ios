# The pane list

*Panes.* Every hub's hosts and the panes their owners marked, in the
hub's own order.

```
┌─ ALICE-LAPTOP ─────────────────────
│ [?] ✳ Claude  add an index      QUESTION │
│     ▌ ~/…/app  alice-laptop/work/1.0  2m │
│ [·] zsh                            QUIET │
│     ▌ ~/…/app  alice-laptop/work/1.1     │
│ [·] codex  refactor the api        QUIET │
│     ▌ ~/…/api  alice-laptop/work/1.2     │
│ [·] tail                           QUIET │
│     │          alice-laptop/logs/1.0     │
│ + pane
┌─ LATER ────────────────────────────
┆ [☾] build-box tail                   1h ┆
```

- A row: the lens's glyph in brackets (`?` `!` `z` `✓` waiting, `⟳`
  working, `✓` done, `·` quiet), the name (the alias, else the agent,
  else the command), what the program says of itself, the state's word
  and how long. Under it the row's directory and the place (see *The
  directory*). A waiting pane has its frame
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
- **`/`** filters by name, place or directory (the whole path, so
  `src/app` leaves one project's panes). Pull down, or `<>`, lists again.
- A hub that cannot be listed says why in a line of its own; the other
  hubs go on. A host that is away says *offline*.

On iPhone Duo's inner display the list stays beside the pane view and
is the strip: see [duo.md](duo.md).

## The directory

The list is not grouped by directory: every row says its own (the
core's `docs/ui-guideline.md` §1.3, since 2026-12-22). A host's rows
stand in the listing's order.

- A row's second line starts with the directory's mark `▌` and the
  directory the pane works in (`cwd` in the listing), both in the
  directory's colour: one of the guideline's twelve, by the hub's pins
  or else by a hash of the path. Two rows of one directory say the same
  path in the same colour, which is what ties them together.
- The path is shortened to a phone's width: `~` for the home directory
  (`/home/alice`, `/Users/alice`, `/root`, as far as the path says),
  and the last segment alone under it (`~/…/app`, `…/www`). The whole
  path is in the name sheet (*Rename*), under the place.
- The directories of a host stand in one column, as wide as the host's
  longest and no wider than 14 characters (a longer one is cut with
  `…`), so the places line up. Where no pane of a host has a directory
  the column is not there.
- A pane with no directory (one this token may not write, or one on a
  host that tells none) starts with a faint `│` and has an empty cell.
- On paper two of the twelve hues (gold, lime) are too pale for text:
  their path is written in the theme's ink and their mark keeps the
  hue, so every path meets 4.5:1 (`ThemeTokens.directoryInk`).
- VoiceOver reads the shortened directory with the row (`in ~/…/app`).

Not here: this list draws no session line and no window row (a card
names its place), so `+ pane` is one row under a host's panes; and the
colour pick, which this client has not got. The pins are read.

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
`GroupsTests`, `LensTests`, `ColoursTests`, `DirectoriesTests`,
`ThemeTests.testADirectorysPathIsWrittenInAnInkThatMeetsFourPointFiveToOne`,
`FlowTests.testTheListShowsEveryHostAndPane`,
`testTheFilterNarrowsTheListByDirectory`.
