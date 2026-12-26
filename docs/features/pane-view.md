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

The open and awake panes as tabs: the state's mark, then `n name`; the
focused one inverted, an open one framed. The directory's mark before the name,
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
focused tile alone and back, as a double tap on a header does. A pane
is added beside the others from the list (*Select several*) or the pane
menu's *Open beside*, in regular width; the bar has no *add a pane*
(the owner, 2026-12-08).

A tile's header: **the state's mark first**, then the directory's rule,
the agent's mark, the name (inverted in `bright` while it waits), the
folder, `⇗ n` while shared, the state's word where the tile is wide,
the size, `_` (later) and `×` (close the tile).

## The state's mark

As the web client draws it (core `docs/ui-guideline.md` §1.2), the same
in the list's rows, the strip's tabs, the tiles' headers, the inbox and
the add menu, with no brackets around it (`StatusMark`):

| State | Mark |
|---|---|
| working | a ring, three quarters drawn, turning once in 1.6 s |
| waiting | a filled chip in the theme's `bright` with the kind's glyph (`!` permission, `?` question, `z` idle, `✓` done) in the ground's colour, its glow breathing |
| done | `✓` in an outlined chip in the ink |
| later | `☾`, dim |
| quiet | nothing, its place kept so the names line up |

With Reduce Motion, or the *effects* setting off, the ring stands still
and the glow does not breathe. The mark is hidden from VoiceOver: the
row, the tab and the header speak the state's word. A question
asked with `muxway ask` shows its answers as buttons under the header.

On iPhone Duo the tiles respect the fold: see [duo.md](duo.md).

## Full screen (regular width)

In regular width (iPhone Duo open) the list stands beside the pane view.
**A split puts it away**, so the tiles have the whole width: the owner's
decision of 2026-12-07, after the first run on the device. A toggle
brings it in and puts it away again.

```mermaid
stateDiagram-v2
    [*] --> Beside: one pane opened
    [*] --> Full: a split opened
    Beside --> Full: a second tile, or the toggle
    Full --> Beside: the toggle, back, or the swipe from the leading edge
    Full --> Beside: back to one tile (closed, not zoomed)
    Beside --> Full: back to a split (if the toggle had brought the list in)
```

- **The toggle** is the first cell of the app's bar, `↔`, *Full screen*:
  a switch, inverted while on, spoken as on or off. It stands in the row
  at the top in portrait and in the side column in landscape, where the
  pane's actions stand; in regular width the bar shows four actions
  before its `..` menu, not three, so the toggle takes no other action's
  place.
- **A single pane has it too.** One pane opens with the list beside it;
  the toggle gives that pane the width.
- **The rule and the owner's choice.** With no choice made, a split (two
  or more tiles, or one zoomed out of them with `⊡`) is full screen and a
  single pane is not. The toggle's choice holds while the view stays a
  split or stays one tile; when it goes from one to the other, or when
  the last tile is closed, the rule is back. A new split always puts the
  list away. Nothing of it is saved: it lives as long as the app runs.
- **Back.** In full screen the bar's back cell `<` and the swipe from the
  leading edge bring the list in, as *back to the list* does in compact
  width. With the list in there is nothing to go back to and no back cell.
- **The strip** stands at the top of the pane view in full screen, as in
  compact width: the list, which is the strip in regular width, is away.
- **Compact width** (the outer display, any iPhone) has no list beside the
  view and no toggle: the tiles have the width already.

No hardware key is bound to it: the core's `docs/ui-guideline.md` has no
row for it yet (an iOS-only action), and a key gets its row there first.

## The size

A writable pane follows its tile: the tile measures how many cells fit
at the *text* setting and asks the host for that size, once per size.
The tile is measured in whole points, down, when its size changes
(`onGeometryChange`), and again when the text size or the switch that
holds measuring off while the keyboard is up changes. Measured with an
`onChange` of a size read in a GeometryReader, the measure ran again
with the layout it changed ("onChange(of: MeasureKey)" and "onChange(of:
CGFloat) action tried to update multiple times per frame" in the owner's
device's console, 2026-12-08).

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
  when the view is left: a window keeps the size it was given; the bar
  no longer offers to give it back (the owner, 2026-12-08). Closing
  the tile keeps the size too.
- A pinch changes the text's size in that tile. *Reflow* (a setting)
  re-cuts the rows of a tile this phone does not size.

## The deck

The bar's keyboard cell (*Input and keys*, a toggle) brings the parked
chips, the command row, the line and the key row, and puts them all
away again, the line included. In compact width (iPhone Duo folded,
any iPhone upright) the deck is away by default and the pane runs down
to the bottom of the screen, the section bar being away there too
([look.md](look.md), *The bars*); in regular width it is out by default.
Each width keeps its own. Typing does not need
it: a tap on the pane's cursor types straight in (*Direct typing*
below).

- **The line** is a box drawn in the theme's ink (two points while it has
  the keyboard) with the `>` prompt inside it; while it is empty and has
  not the keyboard it shows a block cursor `█` and a dim `type here`. The
  whole box, prompt and margin included, takes the keyboard when pressed,
  and is never under 44 pt; the caret is drawn three points wide. It
  grows to six rows. Return, or `[send]`, sends the text
  and then Enter; *Type without Enter* in its menu sends the text alone.
  Correction, capitalisation, smart quotes and smart dashes are off: a
  corrected `--` is a wrong command.
- **The key row**: the keys a phone keyboard lacks, tinted by group,
  `esc` and `⏎` pinned at the ends. Every key is at least 46 pt wide and
  38 pt tall, so an arrow is as easy to press as `^C`. On a host that
  does not take the key grammar only the plain names are offered.
- **The line's menu** (`..`): *Type without Enter*, *Paste* (text onto
  the line; an image alone on the clipboard goes to the pane's inbox as a
  PNG), *Send a file* (the system's picker), *Send a photo or video*
  (the system's photo picker; for both see
  [attachments.md](attachments.md)) and *Clear the line*.
- **The microphone** (`◉`, between the line's menu and `[send]`), where
  the hub has a transcriber: see *The microphone* below.
- **The command row**: the focused program's own commands (Claude
  Code's, Codex's, a shell's starters and the last lines sent to a
  shell). A button sends its command; one that needs an argument fills
  the line. Which program it is, the lens says
  ([lenses.md](lenses.md)): a shell that Claude has exited to is a
  shell, with the shell's row, though its title still begins with
  Claude's spark.
- The deck rides above the system keyboard. The key row and the command
  row are shown in full: the web's *footer narrows* (a week of clicks
  making one row of the buttons used) is not built here.

## Direct typing

A tap on the row the pane's cursor is on (or the row either side of it)
in a writable pane raises the keyboard and types straight into the pane:
each press leaves as it is made, Return as `Enter`, Backspace as
`BSpace`; the header says `▮ DIRECT`. A hardware keyboard's arrows,
Escape, the page keys, Shift-Tab and the grammar's Control letters
arrive as keys. The keyboard is the plain ASCII one with correction,
capitalisation, prediction and smart punctuation off.

The model sends one request per pane at a time, so presses wait in a
queue of at most 256 and leave in order, the text typed while a request
was out together in the next one (`AppModel.direct`). A press the hub
refuses drops the rest of the queue: what follows a lost key would land
where it was not meant to.

```mermaid
sequenceDiagram
    participant O as Owner
    participant T as Tile
    participant D as DirectTyping
    participant M as AppModel
    participant H as Hub
    O->>T: tap on the cursor's row
    T->>D: direct on: takes the keyboard
    O->>D: presses l, s, Return
    D->>M: direct(.text "l"), (.text "s"), (.key Enter)
    M->>H: POST input {"text": "l"}
    Note over M: "s" and Enter wait: one request at a time
    H-->>M: frame
    M->>H: POST input {"text": "s"}
    H-->>M: frame
    M->>H: POST input {"key": "Enter"}
    O->>T: swipe down, or a tap away from the cursor
    T->>D: direct off: the keyboard goes
```

## The keyboard goes

A swipe down anywhere in the app puts the keyboard away, whoever has it
(the line, or the pane while it is typed into directly); dragging a
pane's rows or the list down does too. A tap on a pane anywhere but its
cursor's row puts it away as well.

## Gestures

Tap a tile to focus it; where the program asked for the mouse the tap is
a click at that cell. A tap on the blank above a short screen is a tap on
the pane too (the body is as tall as the tile, its rows at the bottom).

In a writable pane whose program has the mouse (`mouse: true` in the
listing: Claude Code in full screen, OpenCode), a **vertical drag on the
body is the program's wheel**, as on Android: a notch per row of travel,
at the cell under the finger. Dragging down shows older text
(`wheelup`), up newer (`wheeldown`). Such a program runs in tmux's
alternate screen, where the hub sends no history, so the body does not
scroll or bounce under the finger there. A pane without the mouse, or
one this client may only read, scrolls through the history the hub sent,
as before, and sends nothing. A drag that is mostly sideways is the swipe
between panes, never the wheel.

```mermaid
sequenceDiagram
    participant O as Owner
    participant T as Tile body
    participant M as Model (WheelQueue)
    participant H as Hub
    O->>T: drag down 3 rows
    T->>M: wheel(up, 3, x, y)
    M->>H: POST input {"mouse": {"button": "wheelup", "x", "y", "count": 3}}
    O->>T: drag on, 5 rows, then 2 more
    T->>M: wheel(up, 5), wheel(up, 2): gathered while the request is in flight
    H-->>M: 204
    M->>H: POST input {"mouse": {"button": "wheelup", "count": 7}}
    H-->>M: 204
    M->>H: GET the pane: the screen follows
```

The notches of one movement go as one request with a `count`, 50 at
most; the next movement's wait for its answer, gathered, so a long drag
is a few requests and the program keeps up with the hand. A hub from
before the count answers `bad_input` to it: the notches then go one per
request, for the rest of the session. A tap on the cursor's row starts direct typing,
anywhere else it puts the keyboard away. A swipe down puts the keyboard
away. A swipe across the tiles goes to the next or the
previous pane (`Ctrl+]` and `Ctrl+[` on a hardware keyboard; *Next
pane* and *Previous pane* in the menu behind the bar's three dots, for
VoiceOver and for whoever would rather press; the bar has no cell for
it, the owner's word of 2026-12-24). The swipe from the leading edge, or `<`, goes back to the list.

## Security

- Text loses every control character but the newline and is capped at
  4096 bytes before it leaves; a key must fit the protocol's grammar; a
  mouse event must name a real button and a cell, a wheel's `count` is
  1 to 50 and goes with the wheel alone. The hub checks each again.
- The wheel leaves only for a writable pane whose listing says the
  program asked for the mouse (`Wheel.drags`); a read-only pane or one
  without the mouse sends nothing, and the queue keeps four requests at
  most, so a fling never scrolls on after the hand has stopped.
- A read-only pane has no line, no keys and no gesture that sends;
  direct typing does not start there and stops when the focus moves to
  one.
- Direct typing goes through the same gate as the line: text loses its
  control characters, a key must be the grammar's (Escape and the arrows
  are named keys, never their sequences), and the queue holds 256 presses
  at most.
- Pane content is hostile until parsed: only colour and attribute
  sequences and the links a program names are kept (`Ansi`), every other
  escape is dropped, and a link opens only as `http` or `https`.
- A tile shows its own pane or nothing: it knows the pane by its id, an
  answer from another pane at the same address is not drawn, and a tile
  whose pane left the listing closes (`Follow`). The same holds for what
  is remembered of a pane that is no tile now (its last frame and id, its
  last event, a picked row): after every listing it follows its pane to
  the pane's new address or is dropped with it, so the pane that took a
  closed pane's address opens as itself.

Tests: `AnsiTests`, `InputTests`, `TilesTests`, `WindowLayoutTests`,
`TileLayoutTests`, `FollowTests`, `CommandsTests`, `RulesTests`,
`ModelTests` (typing, the cap, keys outside the grammar, a read-only
pane, tiles and zoom, the fit, direct typing's order, its gate and its
cap, a file to the inbox, the wheel: gathered requests of 50 at most,
an older hub's one notch at a time, nothing for a pane without the
mouse or outside the pane), `WheelTests` (a drag's rows to notches, the
queue and its cap, which panes take the drag),
`FlowTests.testADragOnAPaneWithTheMouseTurnsItsWheelAgainstTheThrowawayHub`,
`FlowTests.testCompactWidthPutsTheDeckAwayUntilTheKeyboardCellBringsIt`,
`testATapOnTheCursorRowTypesStraightIntoThePane`,
`testATapOnThePaneOutsideTheLinePutsTheKeyboardAway`,
`testOpenBesideIsOfferedOnlyWhereTwoTilesFit`,
`FlowTests.testOpeningAPaneTypingAndGoingBack`,
`testAReadOnlyPaneHasNoLine`, `testASecondPaneBesideAndZoom`,
`testASplitPutsTheListAwayAndTheToggleBringsItBack` (full screen, on
every simulator: the toggle, back and the edge swipe where the width is
regular, no toggle where it is compact),
`testTheInputLineIsABoxThatSaysWhereToType` (the three themes),
`ModelTests.testASplitIsFullScreenAndTheToggleLastsUntilTheSplitChanges`.

## The microphone

Where the hub has a transcriber (`GET /v1/transcribe` answers 204,
asked once per sign-in and hub) and the focused pane is one this client
may write, `◉` stands in the deck between the line's menu and
`[send]`. Without a transcriber, or on a read-only pane, it is not
there. It is the shared feature of the core's `docs/ui-guideline.md`
(§2, *Microphone*) and `docs/features/transcription.md`; nothing of it
is iOS-only.

- A tap starts a clip. The line's place shows a level meter in block
  characters and the seconds (`● ▁▃▅▇▅▃▁▁ 4 s · tap to stop`); a tap on
  it, `■`, or sixty seconds stops the clip and sends it to be heard.
  Held instead of tapped (half a second or more), `◉` records until the
  finger lifts. `✕` drops the clip.
- The clip goes to the hub as a WAV, 16 kHz mono 16-bit, and the line's
  place says `⟳ hearing…` until the words are back. They land **on the
  line**, after a space when something is typed there. Nothing reaches
  the pane until the owner sends the line.
- The refusals are notices in every client's words: `microphone
  refused`, `no microphone`, `too short` (under half a second, or
  nothing heard), `one clip every five seconds`, `transcriber
  unavailable`.
- The deck must be out: with the deck away there is no microphone (the
  heard words would stand where the owner cannot read them before they
  are sent), and none while typing directly. The watch keeps the
  system's dictation.

```mermaid
sequenceDiagram
    participant O as Owner
    participant A as App
    participant H as Hub
    participant S as Transcriber
    A->>H: GET /v1/transcribe (once per sign-in)
    H-->>A: 204
    O->>A: ◉
    A->>A: the system's permission (the first time), record, meter
    O->>A: ■
    A->>A: microphone closed, WAV 16 kHz mono
    A->>H: POST /v1/transcribe
    H->>S: the clip
    S-->>H: text
    H-->>A: {"text": "run the tests again"}
    A->>A: onto the line, unsent
```

Security:

- The system's microphone permission (`NSMicrophoneUsageDescription`)
  is asked at the first clip, never at launch. The audio session is
  active only while a clip records and there is no background audio
  mode, so the system's recording indicator is honest; a clip is
  dropped when the focus moves to another pane, the deck goes, or the
  app leaves the screen.
- The clip lives in memory (`Clip`), goes to the owner's hub alone over
  the connection every request uses, and is dropped after the answer or
  on `✕`. It is never written to disk and never logged.
- The heard text is cleaned of control characters as typed text is
  (`Json.transcript`, `Input.typed`), shown on the line first, and then
  goes through the input endpoint like anything typed: a hostile
  transcriber cannot type.
- A read-only pane and a hub without a transcriber have no button; the
  model refuses again (`AppModel.hear`), keeps to one clip every five
  seconds and half a second at least before anything leaves, and the
  hub checks the grant, the WAV and its own rate.

Tests: `ModelTests.testAClipsWordsLandOnTheLineAfterASpaceAndNothingIsSent`,
`testAClipTooShortOrTooSoonNeverLeaves`,
`testNoMicrophoneForAReadOnlyPaneOrAHubWithoutATranscriber`,
`testTheHubsRefusalsAreSaidInTheGuidelinesWords`; the flow tests
`testAClipIsHeardOntoTheLineAndNotSent` and
`testAReadOnlyPaneHasNoMicrophone`, with the microphone a made-up tone
(`-uitestClip YES`, a debug build: a simulator has none to speak into)
and the fixture hub's transcriber; the two calls against a real hub
and a stub transcriber are the package's end-to-end tests.

Not verified by a test: a clip from a real microphone (the resampling
of `Recorder`), and the hold with a finger. Both need a device.

## Not built yet

Dragging a header or a tab to swap, split or lay a pane across; copying a block; the names on a
shell's screen as links; completion and the ghost word; the full
keyboard board; the suggestion after the cursor while
typing directly; the changes sheet and the file sheet (a path a pane
prints opened over it). See the plan's review section.
