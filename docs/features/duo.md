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
- **Open** (regular width) the list stays beside the pane view and is
  the strip; the selected rows are the open tiles.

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
tested on the owner's Mac, with faults found and not yet fixed. They
are not in the pull request's gate.**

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

### What the one pose run showed

Run `pose1` on the owner's Mac, 2026-12-07, at `d6c3ed5` (a rerun is
under way the same day; these are the first run's numbers):

| Configuration | Tests | Failed | Skipped |
|---|---|---|---|
| `duo-open` (hinge at π) | 23 | 1 | 5 |
| `duo-half` (hinge at 130°) | 23 | 1 | 6 |

- The one failure in each was
  `testOpenTheBarsStandWhereTheSystemStandsItsOwn`: the test's own
  bookkeeping of which orientation the window was in. It was rewritten
  in `5c41696` to take the window's shape as it finds it. **That
  rewrite has not been run in a pose.**
- u3 passed in `duo-open`: folded, a line half typed, opened (the line
  and the pane kept, the list beside the pane), closed again (kept).
- The tiles' view reported its regions in its own coordinates, for
  example `size 669x559; division 0,320,669,40 off; occlusion
  611,542,37,58 off` on the open device.

### Faults seen in the poses, open

1. **With two tiles on the open and the part-folded Duo, in one
   orientation the first tile is squeezed to a sliver.** Not fixed.
   `TileLayout` was fed exactly the reported sizes and regions, in both
   orientations and both arrangements, on 2026-12-07
   (`testTwoTilesOnTheOpenDuoShareTheAreaWhateverTheInactiveFoldSays`,
   `testTwoTilesOnThePartFoldedDuoEachKeepAUsableSide`): it gives each
   tile half the area and ignores the inactive division, so **the
   fault did not reproduce there**. The layout function takes no
   occlusion region at all. The cause is therefore in the view code or
   in what the system hands the view, and needs a screen to find.
   `testOpenTwoTilesStandSideBySide` now also fails when one tile is
   much narrower than the other, so the next pose run names it.
2. **The pose tests' screenshots are upside down.** Not looked into.
3. Two judgements made from screenshots, not confirmed:
   - Pane content that soft-wraps in a narrow tile is believed to be
     the fixture's own long lines, not a layout fault.
   - With two tiles on the folded Duo the question row seemed to hide
     a pane's first lines. In the code the row is a row of its own
     between the tile's header and its body (a `VStack`), so it takes
     height from the body and cannot lie over it; the body keeps its
     bottom in sight (`defaultScrollAnchor(.bottom)`), so with less
     height the pane's **first** lines scroll out at the top. That is
     the intended behaviour of a terminal, and
     `testAQuestionsRowStandsAboveThePanesBodyNotOverIt` asserts on
     the iPhone and the folded Duo that the body begins under the row.
     What a test cannot say is which of the pane's lines the owner
     expected to see there.

### Not verified

- The pose run is being rerun on the owner's Mac on 2026-12-07. Until its numbers are written here, nothing after
  `d6c3ed5` has been seen in a pose: not the rewritten bars test, not
  the tighter two-tile test.
- **Tiles laid around an ACTIVE division were never exercised on a
  screen.** That rule (the root divider on the fold, each side keeping
  its proportions) is unit-tested with synthetic regions only.
  `testHalfNoTileLiesInTheFold` checks only divisions the system
  reports as active and passes with none.
- A real iPhone Duo: the hinge in the hand, reach on the outer display,
  Split View beside another app.
- `scripts/mac-shots.sh` also saves `duo-innersize-standin-*`
  screenshots of a resizable scene of the inner display's size. They
  are a stand-in, not the open pose, and are never reported as one.
