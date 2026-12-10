# iPhone Duo: the displays, the poses, the fold

The app has two layouts, not one per pose, and picks between them by
size class alone: compact width (the outer display, and any ordinary
iPhone) and regular width (the inner display). It never asks for the
device's name, its orientation or its pose.

## One hierarchy on both displays

*Panes* is a split view: the pane list is its first column and the pane
view its detail.

- **Closed** (compact width) it collapses to the list, and a pane is
  pushed over it. The strip above the tiles lists the open panes.
- **Open** (regular width) the list stays beside a single pane and is
  the strip; the selected rows are the open tiles. **A split puts the
  list away** and the tiles take the whole width, with the strip above
  them; the bar's *Full screen* toggle `↔`, back and the swipe from the
  leading edge bring the list in (the owner's decision of 2026-12-07;
  [pane-view.md](pane-view.md), *Full screen*).

Which tiles are open, the focus, the arrangement, the shares, the line
being typed and what each pane last showed are one model
(`AppModel`), so opening and closing the device loses none of it.

## Where the bars stand

The app draws its own bars (see [look.md](look.md)) and stands them
where the system reports its own would stand: a column at the trailing
side on the outer display and in inner landscape, rows at the top and
bottom elsewhere.

## The fold

The system reports the fold as a *division* region of a view: active
while the device is partly folded, inactive when it lies flat. The tile
layout (`TileLayout` in `Packages/MuxwayProtocol`) takes it:

```mermaid
flowchart TD
    A[tiles: tree of splits, shares] --> B{an active fold in the tiles' area?}
    B -->|no| C[the shares are the frames]
    B -->|yes| D{does the root split run across it?}
    D -->|yes| E[the root divider nearest the fold sits on it, as wide as the fold; each side keeps its own proportions]
    D -->|no: one tile, or the split runs the other way| F[the tile spans the fold: its text scrolls across, its header keeps its controls clear of the fold]
```

- Only frames change. The shares are never written, so a share the
  owner dragged comes back the moment the device is flat again.
- While a fold is active the dividers cannot be dragged.
- **Seated like a laptop** (the fold lying across, active): the tiles
  take what is above the fold and the deck (the parked row, the keys,
  the command row, the line) what is below, in the same order as
  always.

Split View beside another app needs nothing more: the layout reads only
its own size class, safe area and regions.

## What was seen, and what was not

Dated 2026-12-07. **The open and part-folded poses were reached and
tested on the owner's Mac. The faults the first run showed were
changed and the last round passed in the open pose; one test still
fails part-folded. They are not in the pull request's gate.**

### Where the poses run

The owner's rule of 2026-12-07: GitHub's hosted runners are the gate on
every pull request (the Linux suite; on hosted macOS the build, the
packages' tests, iPhone 18 Pro and the **folded** iPhone Duo, the outer
display). A test round (`scripts/e2e.sh`) also includes the owner's Mac
whenever it is reachable, with the open and the part-folded Duo, and no
approval per run; when the Mac or its Xcode 27.3 is out of reach the
round warns, says what was skipped, and does not fail for it
([testing.md](../testing.md)).

- **Folded** (the outer display): the UI tests and the screenshots run
  on the folded iPhone Duo simulator. The bars stand in a column at the
  trailing side, the back swipe works, and every flow of the iPhone run
  passes there too.

### The hinge can be set from a UI test, with Xcode 27.3 beta

With the Xcode 27.3 beta SDK and an iOS 27.3 simulator runtime a UI
test sets the pose itself: `XCUIDevice.shared.hinge?.angle`, in
radians. On the owner's Mac on 2026-12-07 this opened (π), part-folded
(130°) and closed (0) a simulator the script had created and booted
itself (`scripts/mac-hinge-proof.sh`), the displays read from outside
the test after each step.

- It needs Xcode 27.3: the 27.2 runtime answers "Getting hinge angle is
  unsupported on this device". GitHub's `xcode-27` image carries Xcode
  27.2, so **no hosted run can set a pose**.
- `scripts/mac-tests.sh` has two configurations for it, `duo-open` and
  `duo-half`: `MUXWAY_DUO_POSES=open,half` asks for them (a round's
  default) and `MUXWAY_XCODE_BETA` names the Xcode (from the Linux
  side: `MUXWAY_MAC_XCODE_BETA`). The machine's selected Xcode is not
  changed. Without that Xcode or the runtime, the run's summary says
  they were skipped and why.
- Looked for on Xcode 27.2 earlier the same day, and not there:
  `simctl` and `devicectl` have no command for a pose (`simctl io …
  screenConfig power` switches a display's power, which is not a pose
  and crashed the simulator's shell), and the device's files hold none.
  A third-party tool that injects HID events through private
  CoreSimulator entry points was not used.

### What the pose runs showed

The last round on the owner's Mac, by `scripts/e2e.sh` itself, run
`20261207-203218`, 2026-12-07, at `616aff6`: passed, 983 tests in all
with the Linux half and the run's two checks, 0 failed, 98 skipped, in
26 minutes (the round before, with the 27.3 pair, took 38). The Mac's
part (tests / failed / skipped):

| Configuration | Tests | Failed | Skipped |
|---|---|---|---|
| macOS: the packages | 439 | 0 | 72 |
| iPhone 18 Pro, iOS 27.2 | 25 | 0 | 8 |
| iPhone Duo folded, iOS 27.2 | 25 | 0 | 8 |
| `duo-open` (hinge at π), Xcode 27.3 beta | 25 | 0 | 4 |
| `duo-half` (hinge at 130°), Xcode 27.3 beta | 25 | 0 | 5 |

- The iPhone and the folded Duo on the iOS 27.3 runtime ran in the two
  rounds before (25 / 0 / 8 each, as on 27.2) and are no longer part of
  a round (`MUXWAY_COMPARE=1` asks for them).
- **Open, part-folded: now and then the app does not come to rest.**
  In four of ten part-folded runs on 2026-12-07 XCUITest waited its
  whole 60 s for the app to idle ("App animations complete notification
  not received") and went on: after the zsh pane was opened with the
  fold upright, after a turn, and in the two-tile hub test. All four
  were after the change to one deck (`e360c87`); the two part-folded
  runs before it had none, which is too few to blame the change and
  enough to look there first. One run had it at every step
  from one test on, relaunches included, and was stopped; the same
  tests alone, right after, had none. No test fails by it; it costs a
  minute each time. Whether it is the app (something redrawn without
  end in that layout) or the simulator is not established. The open
  and the folded Duo never showed it.
  **Since (issue #6, 2026-12-08 and 09):** it outlived the layout
  loops. With 0 loops in the console, five part-folded runs of the
  app as on `main` had 6, 2, 0, 15 and 13 waits that ran out, the open Duo
  1 in one run, the iPhone and the folded Duo none; a run's summary
  now counts them per configuration (`xcuitest.txt`). A probe in a
  debug build, not kept, logged every 2 s every animation on every
  layer of the app's windows, the run loop's mode and any scroll view
  that was dragged, decelerating or pulled past its top. Through each
  wait that ran out the main thread answered every 2 s in the default
  mode, nothing was being scrolled, and the layers held the same two
  animations as at the times XCUITest did find the app idle: the
  list's pull-to-refresh spinner, paused, and the hidden system tab
  bar's lens. So nothing the app draws keeps moving there. What XCUITest
  waits for is not on the app's layers; what it is stays open.
- The run `20261207-164226` at `fd741b3` was the first of
  `scripts/e2e.sh` with the Mac answering. Every test passed with these
  same counts, and the run failed on its own two checks: the
  simulator's system log, kept there as a trial, held the run's
  throwaway token and a home path (`docs/testing.md`). It is no longer
  kept in a run that has a hub.
- The packages are two test bundles, 405 and 34 tests. The round
  before (`r7-full`, at the tree of `cbd5bdf`) was written down here as
  405: that was the first bundle's line alone, and the count was 439
  then too.
- The skips are by design: the pose tests outside a pose, the hinge
  proof, the two back tests in regular width (nothing to go back to),
  u3 outside `duo-open`, and in `duo-half` the fold-coordinates test,
  since no division is reported inside the tiles' view there (below).
  The 27.3 runtime behaved as 27.2 did.
- **The part-folded failure of `r7-full` was the app's, and is fixed.**
  `testTwoTilesAgainstTheThrowawayHub`, part-folded and upright: "Neither
  element nor any descendant has keyboard focus" on the input line. The
  line stood below the fold, could be pressed, and no keyboard came
  (`line (343,535) hittable true focus false; keyboards 0`). Seated,
  the pane view had a second deck of its own. The keyboard coming up
  takes the room below the fold, the seated layout gave way to the
  other, and the deck that held the line being typed into was thrown
  away. There is one deck now, in the bottom inset in both layouts; while
  the line is typed into, the deck rides above the fold with the tiles
  and the keyboard has the half below it (`line (343,306) focus true;
  keyboards 1 (0,560,669,338)`).
- The throwaway hub now reaches every configuration, the poses
  included, and that test opens two real panes in two tiles on it.
- **Part-folded with the keyboard up, the tiles have 71 pt (2026-12-09,
  issue #13).** Upright, the deck and the section bar above the keyboard
  leave the two tiles a strip of 71 pt, less than a tile's header and a
  question's row. The tile was laid out at its own height and centred
  over its frame, and the question's row, whose narrow form is a
  horizontal scroll view that takes any height offered, ran down over
  the body ("the question's bar lies over the pane's text"). A tile now
  keeps its header and question from its top and clips what does not
  fit, and the row takes its own height.
- u3 passed in `duo-open`: folded, a line half typed, opened (the line
  and the pane kept, the list beside the pane), closed again (kept).
- The first pose run (`pose1`, at `d6c3ed5`) had 23 tests in each pose
  and one failure in each, `testOpenTheBarsStandWhereTheSystemStandsItsOwn`;
  that was the split view's fault below, not the bars'.

**Orientation on the open Duo**, as the simulator has it: the device's
`.portrait` gives a landscape interface, `.landscapeLeft` a portrait
one, `.landscapeRight` a portrait one upside down. The tests go by the
window's shape, never by the name of the orientation, and a capture is
turned by the device's orientation so it is saved upright.

### The list and the pane view in regular width: the app's own row

Found on the screen on 2026-12-07: in a portrait window of the inner
display (669 pt wide, regular width) `NavigationSplitView` laid its
sidebar **over** a full-width detail. The first of two tiles sat under
the 320 pt list, a sliver of it showing; a single pane lost its left
half; and after a turn to portrait the list was hidden with nothing to
bring it back.

Since `a557dca`, in regular width the split view's sidebar is put away
(`.detailOnly`) and the list and the pane view are a row of the app's
own inside the detail column (`App/Muxway/UI/PanesSection.swift`).
When the split view changes its columns by itself (a turn, a swipe from
the edge) they are put away again after its update, once per change,
from the binding the split view writes through (nothing observes the
value with an `onChange`): written back inside its update, the split
view set them again in the same frame, and the owner's device said "onChange(of:
NavigationSplitViewVisibility) action tried to update multiple times
per frame" (2026-12-08).
In full screen (a split, or the toggle) the row holds the pane view
alone.
Part-folded with the fold upright and active, the list ends at the fold
and the pane view begins after it (`TileLayout.beside`). Compact width
is unchanged.

**This replaces a placement of the system's with the app's own**, which
AGENTS.md section 4 ("the system says where; the app draws what") does
not provide for. It is written down as a deviation in the plan's review
and waits for the owner's eye.

### Faults seen in the poses, and what became of them

1. **Two tiles upright, the first squeezed to a sliver.** Not the tile
   layout: fed the reported sizes and regions (`size 669x559; division
   0,320,669,40 off; occlusion 611,542,37,58 off`), in both
   orientations and both arrangements, `TileLayout` gives each tile
   half the area (unit tests, the simulator's real inputs among them).
   It was the split view above. Changed in `a557dca`;
   `testOpenTwoTilesStandSideBySide` turns the device both ways and
   fails when a tile lies under the list or is a sliver; it passed in
   both poses in `r7-full`.
2. **The pose tests' screenshots were upside down.** The orientation
   mapping above; captures are turned since `a557dca`.
3. **A question's answers were pushed past the edge of a narrow tile**
   (two tiles on the folded Duo, 189 pt each): the first answer was cut
   and could not be pressed. Since `cbd5bdf`, where the question and
   its answers do not fit, the answers come first and the text after
   them, scrolling. **That changes the order in narrow tiles only, and
   whether it agrees with the core's `docs/ui-guideline.md` is the
   owner's call.** The row never covers pane text: it is a row of its
   own between the tile's header and its body, the body keeps its
   bottom in sight, and `testAQuestionsRowStandsAboveThePanesBodyNotOverIt`
   asserts on the iPhone and the folded Duo that the body begins under
   the row.
4. **Box drawing broken by soft wrapping was the fixture's own.**
   Against the real throwaway hub a writable pane is fitted to its tile
   and its frames are whole; a read-only wide pane is scaled, not
   wrapped.

### The outer display, after the owner's first days with it (2026-12-08)

The owner uses the folded Duo's outer display alone, and asked for:
the pane down to the bottom with the deck behind the bar's keyboard
cell; a tap on the cursor typing straight in; the keyboard going on a
swipe down or a tap away from the line; wider keys; the strip's tabs
carrying the state's glyph; pixel icons in the bars; no *K*, *add a
pane*, *give the size back* or *open beside* there (open beside showed
a second tile for a moment, then it went). Opened from the outer
display, the split view put its own sidebar button on a row of its own
above the list; the button is removed (`toolbar(removing:
.sidebarToggle)`) on both columns and the detail column's bar hidden
where the column is made. See
[pane-view.md](pane-view.md) and [look.md](look.md), and the plan
`docs/plans/2026-12-08-duo-cover-polish.md`.

### Not verified

- The hosted macOS job runs none of this (Xcode 27.2).
- **The tiles' own root divider on an active fold is reached since full
  screen** (a split puts the list away, so two tiles span the fold).
  Part-folded with the fold upright (a round on the owner's Mac, 2026-12-08), the tiles'
  view reported `size 867x374; division 455,-83,40,669 on` and the
  layout gave `tile 0 0,0,455,374; tile 1 495,0,371,374`: the divider is
  the fold, each tile on its own half (`testHalfNoTileLiesInTheFold`,
  both ways up, passed). Seated, the tiles end above the fold and the
  deck stands below, as before. With the list in (one pane, or the
  toggle) the list ends at the fold and the pane view begins after it,
  as before.
- A real iPhone Duo: the hinge in the hand, reach on the outer display,
  Split View beside another app.
- `scripts/mac-shots.sh` also saves `duo-innersize-standin-*`
  screenshots of a resizable scene of the inner display's size. They
  are a stand-in, not the open pose, and are never reported as one.
- **StandBy in the tent and the book pose**, where the phone's widget
  ([widget.md](widget.md)) is meant to stand. The Duo simulator has no
  StandBy; nobody on this side has seen it.
