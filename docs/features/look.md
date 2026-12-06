# The look

Retro, and standing where Apple's guidelines put things: look **D2**,
the owner's decision of 2026-12-06.

**The system says where; the app draws what.**

## The bars

The system's tab bar and navigation bar are hidden; neither can be made
square, opaque and monospaced through public API. The app draws both:

- **The section bar**: *Panes*, *Inbox*, *Mail*, *Settings* as square
  cells in the theme's ink, a text glyph over a caps label, the selected
  one inverted, a count as `[2]` in the cell's corner.
- **The screen's actions**: back (`<`), then up to three actions of the
  screen in front as square cells, the rest behind `..`, which opens a
  system menu.

Where they stand is the system's answer. Every screen puts a probe
behind its content that reads `toolbarVerticalEdge`, the edge the system
would stand its own bars on. With an edge (iPhone Duo's outer display,
and its inner one in landscape) the app's cells are one column on that
side, in the room the system left beside the content, the actions at
the top under the status area and the sections at the bottom. Without
one (an ordinary iPhone, the inner display in portrait) the title and
actions are a row at the top and the sections a row at the bottom.

```mermaid
flowchart TD
    S[each screen] -->|BarProbe: toolbarVerticalEdge, frame| C[ChromeState]
    S -->|appBar: title, actions, back| C
    C --> R{edge?}
    R -->|trailing or leading| V[one column on that edge: actions on top, sections at the bottom]
    R -->|none| H[title and actions on top, sections in a row at the bottom]
```

Sheets, menus, alerts, confirmation dialogs, the keyboard, the status
bar and notifications stay the system's own.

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
