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

**The open pose has not been seen, and it is the main way this app is
meant to be used.** That is the largest gap in this client.

- **Folded** (the outer display): the UI tests and the screenshots run
  on the folded iPhone Duo simulator. The bars stand in a column at the
  trailing side, the back swipe works, and every flow of the iPhone run
  passes there too.
- **Open and part-folded: not reachable from a script.** Looked for on
  Xcode 27.2 on 2026-12-07, and not found:
  - `simctl` has no subcommand for a pose, a hinge or the active
    display. `simctl io <device> screenConfig power` can switch a
    display's power, but that is not a pose: with the outer display
    powered off the simulator's system shell crashed and did not come
    back, and the inner display showed nothing of an app.
  - `devicectl` has orientation, a resizable scene (`appResize`) and
    display *information*, and inside CoreDevice an action that
    *reads* the hinge angle; nothing that sets it.
  - XCUITest's framework for the simulator has no API that names a
    fold, a hinge or a posture.
  - The device type's profile and a device's own files hold no pose.
  - Apple's pages name Device Hub's on-screen controls and nothing
    else; a developer-forum thread asking for a supported programmatic
    way has no answer.
  - One third-party tool sets the hinge angle by injecting HID events
    through private CoreSimulator and SimulatorKit entry points. That
    is undocumented API on the owner's Mac and on hosted runners, and
    was not used; whether to build on it is the owner's decision.
- **A stand-in, labelled as one**: `scripts/mac-shots.sh` also puts the
  app into a resizable scene of the inner display's size
  (`devicectl device appResize`) and saves `duo-innersize-standin-*`
  screenshots. It shows the regular-width layout: the list beside the
  pane, the tiles side by side. It is **not** the open pose: it has no
  fold, no camera region, and the system does not stand its bars at the
  side there. It is never reported as "Duo open".
- **What rests on an assumption**: the fold's layout (`TileLayout`) is
  unit-tested with synthetic regions, and that the system reports a
  region's frame in the view's own coordinates is taken from Apple's
  page, not from a screen.

**What the owner could do by hand.** Whether a simulator keeps its pose
across a shutdown is not known; it can be found out in two minutes: boot
a simulator named `muxway-duo-open` (created for this, kept), open it in
Device Hub, press *open*, and say so. If `devicectl device info
displays` then names the inner display as the main one and still does
after a shutdown and a boot, that simulator can carry the open
configuration of the UI suite on the owner's Mac (not on a hosted
runner, where nobody can press the button).
