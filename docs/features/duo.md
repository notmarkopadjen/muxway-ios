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

On the simulator (iOS 27.2) the **folded iPhone Duo's outer display** is
what the UI tests and the screenshots cover: the bars stand in a column
at the trailing side there, the back swipe works, and every flow of the
iPhone run passes on it too.

**No unfolded or part-folded pose was seen.** The simulator's hinge
moves only by hand in its window and no command sets it. The fold's
layout is unit-tested with synthetic regions (`TileLayoutTests`: no
fold, a fold along each axis, active and inactive, one to four tiles),
and how the system reports a region's frame to this view is taken from
Apple's page, not from a screen. The inner display, the fold under
tiles and under the deck, the reach of a thumb on the outer display and
Split View are the owner's to check on the device.
