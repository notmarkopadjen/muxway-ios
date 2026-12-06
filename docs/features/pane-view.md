# The pane view

One to four panes on one screen, a strip of tabs to switch, and one deck
for the focused pane.

```
[1 claude]* [2 zsh] [3 codex]~
┌──────────────────────────────────────────┐
│ ✳ add an index  app   ? QUESTION 52×30 _ │
│ ? Run the migration? [yes] [no] [always] │
│ $ make migrate                            │
└──────────────────────────────────────────┘
later: ┆☾ tail┆
[/clear] [/compact] …
> ______________________________ [..] [send]
[esc] [Tab][S-Tab][^C][↑][↓][←][→] …      [⏎]
```

## The strip

The open and awake panes as tabs, `[n name]`, with `*` when the pane
waits (in the theme's `bright`), `~` while it works, `+` when its turn
ended; the focused one inverted. The directory's mark before the name,
`✉ n` after it, a rule in the talk hue under the tabs of a group. A tap
on a tab brings that pane into the focused tile. Parked panes are not in
the strip: they are the *later* chips above the line, and a tap wakes
one. In regular width the list beside the view is the strip.

## Tiles

Up to four panes share the screen in a tree of splits, the same tree
every client draws (`Tiles`, `WindowLayout`). `▦` in the bar's menu
steps through the presets for the count (row, column, and with three or
four a main pane left or on top, with four a grid); *Equal shares*
resets the shares; a drag between two tiles changes them. `⊡` zooms the
focused tile alone and back, as a double tap on a header does. `+`
opens the add menu: a new pane beside the focused one, a new session,
the parked panes, then every other pane; with four open a pick replaces
the focused tile.

A tile's header: the directory's rule, the agent's mark, the name
(inverted in `bright` while it waits), the folder, `⇗ n` while shared,
the state, the size, `_` (later) and `×` (close the tile). A question
asked with `muxway ask` shows its answers as buttons under the header.

On iPhone Duo the tiles respect the fold: see [duo.md](duo.md).

## The size

A writable pane follows its tile: the tile measures how many cells fit
at the *text* setting and asks the host for that size, once per size.

```mermaid
sequenceDiagram
    participant T as Tile
    participant M as AppModel
    participant H as Hub
    T->>M: measured(cols, rows)
    alt the tiles are every pane of one window
        M->>H: POST resize {cols, rows, scope: window, layout}
    else another tile of the window carries the fit
        M->>M: held: nothing is sent
    else
        M->>H: POST resize {cols, rows, scope: window, zoom}
    end
    H-->>M: pane, held?
    M->>T: drawn at the text size, or scaled when held
```

- Tiles that are panes of one tmux window share one fit: the focused
  one carries it and the others are *held*, drawn scaled to the pane's
  own columns. When the tiles are every pane of one window the window
  fits as one, laid out as the tiles are.
- A pane the host could not size as asked says `held`, or `held by
  <token> · <client>` when another client's fit holds the window. A
  touch on such a tile sends this phone's fit again, two seconds apart
  at most: the client touched last wins.
- Nothing is asked while the keyboard is up, and nothing is handed back
  when the view is left: a window keeps the size it was given. *Give
  the size back* in the bar's menu returns it to tmux.
- A pinch changes the text's size in that tile. *Reflow* (a setting)
  re-cuts the rows of a tile this phone does not size.

## The deck

- **The line** grows to six rows. Return, or `[send]`, sends the text
  and then Enter; *Type without Enter* in its menu sends the text alone.
  Correction, capitalisation, smart quotes and smart dashes are off: a
  corrected `--` is a wrong command.
- **The key row**: the keys a phone keyboard lacks, tinted by group,
  `esc` and `⏎` pinned at the ends. On a host that does not take the key
  grammar only the plain names are offered.
- **The command row**: the focused program's own commands (Claude
  Code's, Codex's, a shell's starters and the last lines sent to a
  shell). A button sends its command; one that needs an argument fills
  the line.
- `K` in the bar hides and shows the two rows. The deck rides above the
  system keyboard.

## Gestures

Tap a tile to focus it; where the program asked for the mouse the tap is
a click at that cell. A swipe across the tiles goes to the next or the
previous pane (`Ctrl+]` and `Ctrl+[` on a hardware keyboard, `<>` in the
bar). The swipe from the leading edge, or `<`, goes back to the list.

## Security

- Text loses every control character but the newline and is capped at
  4096 bytes before it leaves; a key must fit the protocol's grammar; a
  mouse event must name a real button and a cell. The hub checks each
  again.
- A read-only pane has no line, no keys and no gesture that sends.
- Pane content is hostile until parsed: only colour and attribute
  sequences and the links a program names are kept (`Ansi`), every other
  escape is dropped, and a link opens only as `http` or `https`.
- A tile shows its own pane or nothing: it knows the pane by its id, an
  answer from another pane at the same address is not drawn, and a tile
  whose pane left the listing closes (`Follow`).

Tests: `AnsiTests`, `InputTests`, `TilesTests`, `WindowLayoutTests`,
`TileLayoutTests`, `FollowTests`, `CommandsTests`, `RulesTests`,
`ModelTests` (typing, the cap, keys outside the grammar, a read-only
pane, tiles and zoom, the fit),
`FlowTests.testOpeningAPaneTypingAndGoingBack`,
`testAReadOnlyPaneHasNoLine`, `testASecondPaneBesideAndZoom`.

## Not built yet

Dragging a header or a tab to swap, split or lay a pane across; the
wheel where the program has the mouse; copying a block; the names on a
shell's screen as links; completion and the ghost word; the full
keyboard board; the microphone; direct typing on a hardware keyboard;
the changes sheet and the file sheet. See the plan's review section.
