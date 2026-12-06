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

## Security

A row is drawn only for a pane the hub listed for this token, and a
control only where the listing says it may be used: a read-only pane has
no *later*, no rename, no `+ pane`. Names, titles and commands come from
a hub and are cleaned of control characters before they are shown.

Tests: `ModelTests.testAHubIsListedWithItsHostsAndPanes`,
`testPickedRowsOpenSideBySide`, `testLaterParksAPaneAndWakeBringsItBack`,
`GroupsTests`, `LensTests`, `ColoursTests`,
`FlowTests.testTheListShowsEveryHostAndPane`.
