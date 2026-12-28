# The look

Retro, and standing where Apple's guidelines put things: look **D2**,
the owner's decision of 2026-12-06.

**The system says where; the app draws what.**

## The bars

The system's tab bar and navigation bar are hidden; neither can be made
square, opaque and monospaced through public API. The app draws both:

- **The section bar**: *Panes*, *Inbox*, *Mail*, *Settings* as square
  cells in the theme's ink, a pixel icon over a caps label, the selected
  one inverted, a count as `[2]` in the cell's corner. It stands
  wherever a section's own screen is in front (the pane list, the
  inbox, the mail, settings and their pages) and is **away while the
  pane view has the screen**: in compact width whenever a pane is open,
  in regular width in full screen. With the list beside the pane (the
  open Duo) the list is on the screen and so is the bar. The pane takes
  the room; back, or the swipe from the leading edge, brings the list
  and the sections with it. What waits is still in sight in the pane
  view: a waiting pane's glyph on its tab in the strip, and the
  notifications. (The owner's word of 2026-12-24, issue #60; rule:
  `AppModel.sectionBarShown`.)
- **The screen's actions**: back, then up to three actions of the
  screen in front as square cells, the rest behind the three dots, which
  open a system menu.
- **The icons** are drawn on the pixel face's grid, nine by nine
  (`PixelIcon`): a terminal for *Panes*, a tray for *Inbox*, an envelope
  for *Mail*, a gear for *Settings*, an arrow for back, a moon for
  *later*, a keyboard for the deck and the
  keys, and so on for every action. Two points a pixel, three at the
  larger text sizes. Each cell's spoken name, and the section's caps
  label, say what it does in words: nothing rests on the picture alone.
  The menu behind the three dots lists its actions by name.
- **The pane view's cells** are *later* and the keyboard
  cell, which brings the deck and puts it away (in regular width the
  full-screen toggle first), then the three dots with everything else.
  There is no cell for the next pane: it is a swipe across the pane, a
  chord on a keyboard, and two rows of the three dots' menu (issue
  #62). There is no *add a pane* and no *give the
  size back* in either width; a second tile's *open beside* is offered
  in regular width only, where there is room for it.

Where they stand is the system's answer. Every screen puts a probe
behind its content that reads `toolbarVerticalEdge`, the edge the system
would stand its own bars on. With an edge (iPhone Duo's outer display,
and its inner one in landscape) the app's cells are one column on that
side, in the room the system left beside the content, the actions at
the top under the status area and the sections at the bottom. Without
one (an ordinary iPhone, the inner display in portrait) the title and
actions are a row at the top and the sections a row at the bottom.

The screens' reports are not the only word. When none reports an edge
the bars stand at the side the window itself keeps free: a safe area of
56 pt or more at one side and none at the other (84 pt at the right on
iPhone Duo's outer display and on its inner one in landscape; an
ordinary iPhone in landscape has the same at both sides, and rows). On
the owner's folded Duo no report was left once, the bars fell back to
rows, and the column the system keeps free stood empty beside them
(2026-12-28); `FlowTests.testTheBarsStandInTheSystemsColumnWithNoEdgeReported`
runs the app with the reports switched off.

```mermaid
flowchart TD
    S[each screen] -->|BarProbe: toolbarVerticalEdge, frame| C[ChromeState]
    S -->|appBar: title, actions, back| C
    W[the window: EdgeProbe] -->|a safe area at one side alone| C
    C --> R{edge, or a free side?}
    R -->|trailing or leading| V[one column on that edge: actions on top, sections at the bottom]
    R -->|none| H[title and actions on top, sections in a row at the bottom]
```

A probe reports its screen's frame in whole points
(`onGeometryChange`) and its edge whenever its body is drawn, once the
update that drew it is over. Nothing observes the edge: an `onChange`
of it ran twice in one frame while the open Duo turned, and so did a
`task(id:)`, which is an `onChange` underneath (2026-12-10, issue #19).
`ChromeState`
keeps the probes to itself and publishes only what the bars are laid
out from (the edge, and the room beside the screens), each when it
changed. Published as they were, every probe a screen wrote moved the
bars, the bars moved the screen's frame, and the probe wrote again in
the same frame: "onChange(of: ProbeValue) action tried to update
multiple times per frame" in the owner's device's console (2026-12-08).
The window's edges and the keyboard are written only when they change.
The same rule holds for every measurement of the app's: whole points,
`onGeometryChange`, written only when changed (a tile's width, a pane's
fit), and the split view's sidebar is put away after the split view's
own update (see [duo.md](duo.md)). The run's console check (s18, see
[testing.md](../testing.md)) fails a configuration whose console holds
such a loop.

Sheets, menus, alerts, confirmation dialogs, the keyboard, the status
bar and notifications stay the system's own.

## The edges and the corners

The background is black (or paper) edge to edge; nothing that carries
meaning lies outside the safe area, under a rounded corner or under an
occlusion (the camera, the status area). The safe area alone is not
enough: on iPhone Duo's inner display in landscape it is nothing at the
top and the leading side, and on the owner's device the title's first
letter and the list's last rows lay under the corners (2026-12-07).

`EdgeProbe` reads, from the window, the safe area and the same with the
corners adapted (`UIView.LayoutRegion.safeArea(cornerAdaptation:)`):
*across* moves a row along the top or bottom edge in from the corners at
its ends, *down* moves a column along a side in from the corners above
and below. As the simulators report them (window; safe area top, left,
bottom, right; across; down; corner radius):

| Display | Window | Safe | Across | Down | Radius |
|---|---|---|---|---|---|
| iPhone 18 Pro, portrait | 402×874 | 62,0,34,0 | 62,18,34,18 | 62,0,34,0 | 62 |
| iPhone 18 Pro, landscape | 874×402 | 0,62,20,62 | 0,62,20,62 | 18,62,20,62 | 62 |
| iPhone Duo folded (outer) | 466×678 | 0,0,34,84 | 0,2,34,84 | 17,0,34,84 | 8 at the fold, 59 outside |
| iPhone Duo open, landscape | 951×669 | 0,0,34,84 | 0,16,34,84 | 16,0,34,84 | 55 |

- The top row and the section row take *across* at their ends.
- The side column ends above the bottom's safe area and its corner
  (*down*), and starts below the status area's occlusion.
- With the bars at the side the content ends a little above the bottom's
  safe area, so a list never scrolls its rows on under the home indicator
  and the corner (not while the keyboard is up: then it ends at the
  keyboard).

`FlowTests.testNothingMeaningfulLiesUnderACornerOrOutsideTheSafeArea`
holds the title, the list's rows (their drawn boxes), the tiles' headers,
the line, `[send]` and every bar cell to the window's safe area, the
corners (inside *across* or *down*, and inside the rounded outline of the
reported radii) and the active occlusions, on the list, a pane and two
tiles, in each orientation the simulator takes; the side column's cells
are held to the window, the outline, *down* and the occlusions, since
they stand where the system stands its own bars.

The plan's fallback (the pane view's actions back in the system's
toolbar, look D1, if the back swipe could not be kept) was **not
needed**: the first run on the simulators showed the swipe gone with
the bar hidden, and the delegate above brought it back.

## What the app-drawn bars owe

The system no longer gives these, so the app does, and each has a test:

| Owed | How | Test |
|---|---|---|
| The back swipe from the edge | the navigation containers stay, only their bars are hidden; UIKit switches the pop gesture off with the bar, so each screen hands the gesture a delegate that lets it begin when there is something to go back to (`BackSwipe`) | `FlowTests.testTheEdgeSwipeGoesBackToTheList`, on an iPhone and on the folded iPhone Duo simulator |
| A label, a trait and a value on every cell | `accessibilityLabel`, *selected*, *tab bar*, the count spoken as "2 waiting" | `testEveryBarCellIsLabelledAndLargeEnough`, the accessibility audit |
| A 44 pt target | every cell is at least 44 by 44 pt, whatever is drawn | the same |
| Dynamic Type and Bold Text | glyphs and labels scale with the text size up to the cell; headings give way to the bold terminal face at accessibility sizes | `testTheLargestTextSizeCutsNothingThatCarriesMeaning` |
| A pressed state | a pressed cell inverts, as a selected one does | by eye |
| Increase Contrast | dim text takes the ink | by eye |
| Reduce Motion | the tube warming up is off | by eye |

## Themes

The family's three, as a setting: **amber** (the default), **green** and
**paper**, with the values of the core's `docs/ui-guideline.md` 1.5
(`ThemeTokens` in `Packages/MuxwayProtocol`). A waiting pane is the
theme's own `bright`, never another theme's colour. The key and command
rows keep their group tints.

**Contrast.** Every pair of text and ground the app uses is tested to
meet 4.5:1 (`ThemeTests`). The guideline's `dim` does not, as text, on
amber's background (4.46:1) or on paper's panel (4.34:1): dim *text*
here is the same hue lifted just over the line (`#a87100`, `#566656`),
and the guideline's value stays for rules and marks. `faint` is for
rules only.

## Type

Monospace everywhere. Chrome is Menlo, which the system carries with a
bold. Pane content is the bundled DejaVu Sans Mono (see
`THIRD_PARTY.md`), whose box drawing and block glyphs line up row to
row; it has the same advance as Menlo, so a bold cell keeps its column.
Headings are a 5 by 7 pixel face drawn by the app itself, with no font
file. Sharp corners, box-drawing rules, no glass in the app's own layer.
