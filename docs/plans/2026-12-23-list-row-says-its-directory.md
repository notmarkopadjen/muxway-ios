# Feature: the list's row says its directory

> The owner's go-ahead of 2026-12-23 on issue #52 (*"do the four client
> issues"*), which is this plan's approval. Pairs with the core's
> notmarkopadjen/muxway#511, which changed §1.3 of `docs/ui-guideline.md`.
> Replaces issue #46, which described the grouped list.

## 1. Goal

The core's pane list is no longer grouped by directory: every row says
its own, after the directory's mark, in the directory's colour, and the
directories of a host stand in one column.

This client never drew the directory groups: its list is a host's panes
as cards, in the listing's order. So nothing is taken out. What differs
from the new §1.3, and is done here:

- A row's second line starts with the directory's `▌` and then the
  directory, shortened (`~` for the home directory, the last segment on
  a phone's width), both in the directory's colour. Until now the last
  segment alone stood there, in the row's ink.
- A pane with no directory starts with a faint `│` and no path. Until
  now it had no mark.
- The directories of a host stand in one column, as wide as the host's
  longest and no wider than 14 characters, so the places line up. Where
  no pane of a host has a directory the column is not there.
- The filter also reads the directory, the whole path.
- The whole path is in the name sheet, under the place.

Out of scope, and said in the pull request:

- **The session line and the window row.** This list has neither: a
  card names its place (`host/session/window.pane`). They are not added
  here, so `+ pane` stays one row under a host's panes.
- **The colour pick.** This client reads the hub's pins and has no pick;
  §1.3 hangs it on a row's `▌` where a client has one. Not added.

## 2. Design

```mermaid
flowchart LR
    L[listing: cwd per pane] --> D[Directories.short / column / cell]
    L --> C[Colours.of: pin, else formula]
    C --> T[ThemeTokens.directoryInk: the hue, or the ink where the hue is under 4.5:1]
    D --> R[PaneRow: mark, directory, place]
    T --> R
    L --> F[Directories.matches: name, place, directory]
    F --> R
```

- `MuxwayProtocol/Directories.swift`, new, Foundation only, a port of
  the web client's `term/projects.ts`: `home(of:)`, `short(_:segments:)`,
  `column(_:)`, `cell(_:width:)` and `matches(_:filter:)`.
- `ThemeTokens.directoryInk(_:)`: the ink a path is written in. The
  directory's hue where it meets 4.5:1 on the theme's ground, else the
  theme's ink. Section 4 of `AGENTS.md` asks 4.5:1 of every text; two of
  the paper set's twelve (gold, lime) are under it as text, so their
  path is written in the ink and their mark keeps the hue. This is a
  deviation from §1.3 on paper for those two, made for the rule.
- `PaneRow` takes the host's column width and draws the line; the
  focused (inverted) row keeps the ground's colour for all of it.
- `NameSheet`'s heading says the whole path under the place.

Nothing is stored. No new request.

## 3. Protocol and API changes

None. `cwd` and `GET /v1/colours` are read as before.

## 4. Security analysis

- Nothing new crosses a trust boundary. `cwd` comes from the hub's
  listing, only for a pane this token may write, and was already drawn
  (its last segment) and hashed. It is still dropped by `Json` when it
  holds a control character or is over long, and is drawn as text, cut
  to the column, never interpreted.
- The filter compares text on the phone; nothing typed there is sent.
- The path is not logged and goes into no request, widget or
  notification. VoiceOver reads the shortened form with the row.
- No new dependency.

## 5. Privacy check

Fixtures and docs use `alice-laptop` and `/home/alice/src/app`. No real
host, person or path.

## 6. Test plan

| # | Test | Kind | Expected |
|---|------|------|----------|
| 1 | `DirectoriesTests.testAPathWithAControlCharacterNeverReachesARow` | unit (security) | the listing drops such a `cwd`; the row has the faint bar's empty cell |
| 2 | `DirectoriesTests.testHomeIsATildeAndALongPathKeepsItsLastSegments` | unit | the web client's forms |
| 3 | `DirectoriesTests.testAHostsDirectoriesStandInOneColumn` | unit | width of the longest, 14 at most, 0 with no directory; cells padded and cut |
| 4 | `DirectoriesTests.testTheFilterReadsTheWholePath` | unit | name, place and path match; a pane with no directory matches by name |
| 5 | `ThemeTests.testADirectorysPathIsWrittenInAnInkThatMeetsFourPointFiveToOne` | unit | all twelve, all three themes |
| 6 | `FlowTests.testTheListShowsEveryHostAndPane` | UI (smoke) | a row's label says its directory; screenshot `list` |
| 7 | `FlowTests.testTheFilterNarrowsTheListByDirectory` | UI | a path leaves that directory's rows; screenshot `list-filter-directory` |

## 7. Documentation

`docs/features/panes.md` (the sketch, the row, the filter),
`docs/features/pane-names.md` (the folder).

## 8. Implementation steps

1. `Directories`, `directoryInk`, their tests.
2. The row, the filter, the name sheet, the UI tests, the docs.

---

## Review (after implementation)

- [x] Diff matches the plan, deviations explained here: one more change,
  found in the open Duo's screenshot. With the column before the place,
  a read-only row in the narrow list broke *read only* over two lines;
  those words now stay on one line and the place gives way.
- [x] Security rules (AGENTS.md section 2) hold
- [x] Privacy check passed: `scripts/prepush-check.sh` clean and diff read
- [x] Docs and diagrams updated

Not seen in a screenshot: the faint `│` of a row with no directory. The
fixture hub's listed panes all have one; the cell is unit-tested, its
drawing is not.

## Test run

In the pull request (#54).
