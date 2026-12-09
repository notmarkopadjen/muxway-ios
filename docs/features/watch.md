# The watch

An Apple Watch app, complications for any face and a widget for the
Smart Stack. The watch **holds no token and reaches no network of its
own**: it asks the iPhone app, which lists, ranks, reads and writes for
it, and it draws the answers.

## The board

The first screen lists every pane, ranked as every client ranks them
(`Board.rank`): what waits first. A row is the lens's glyph, the name
(with `✉ n`), the state's word and, with *notification text* on, the
notice's text. A waiting pane is in the theme's attention hue, a
working or parked one dim; the glyph and the word carry the meaning.

The first line names a problem when there is one: **no phone** (the
iPhone cannot be reached), **no board yet**, **paused**, **stale** (the
board is older than ten minutes).

## A pane

A tap opens the pane: its last 40 lines in colour, scrolled with the
crown, asked again every three seconds while it is open. Claude Code's
screen is reshaped for a small one. The primary action, and so a double
tap, opens the **reply menu** and sends nothing:

- a question's fixed answers;
- the choices Claude Code itself draws (`1.` `2.` `3.`);
- the common keys: Enter, Esc, `^C`, Tab, S-Tab, ↑, ↓;
- *type…*: the system's own input (dictation, scribble, the keyboard),
  sent with Enter;
- *later* or *wake*;
- *phone*: the iPhone app opens the pane.

The menu's first line says how the last request went, in words.

## How it travels

```mermaid
sequenceDiagram
    participant W as Watch app
    participant P as iPhone app (woken by the message)
    participant G as WatchGate
    participant H as Hub
    W->>P: /board
    P->>H: GET /v1/hosts, /v1/panes (every hub, if the listing is older than 10 s)
    P-->>W: board: rows ranked, computed at, the theme
    W->>P: /pane/key {id, key of the row, Enter}
    P->>G: allowed? listed? writable? whitelisted? under the limit? seen before?
    G->>H: POST /v1/panes/…/input {"key":"Enter"}
    H-->>G: 204
    P-->>W: /pane/done {id, ok}
    Note over P,W: after each listing the phone also sets the board as the application context
```

Requests and answers are the `Wire` messages every muxway watch speaks,
as the body of a WatchConnectivity message. The board also travels as
the application context after every listing, so the watch and its
complications have it without asking when the phone was recently used.
A widget reloads when a board arrives.

The summary and its words (`?2`, *2 waiting of 5*) are `Glance`, shared
with the iPhone's widget ([widget.md](widget.md)), and the Lock Screen
widgets of the phone are the complications' own views.

## Complications and the Smart Stack

- **Summary** (circular, corner, inline): `?2` while panes wait, `⟳1`
  while some work, `✓` when all is quiet, `–` when the board is not
  current; circular draws the waiting ones as a part of all.
- **Rows** (rectangular): the top three rows, or two and `+n more`. This
  is the one the Smart Stack takes; it is lifted there while a pane
  waits and the board is current.

watchOS has no third-party faces: these stand in for the Wear OS watch
face. A face tints or inverts whatever it holds, so no state is told by
colour alone.

## Install

The watch app and its widgets are built into the iPhone app: an archive
carries `Muxway.app/Watch/MuxwayWatch.app` with the widgets inside it
(see [testflight](testflight.md)). Once the iPhone app is installed,
from Xcode or TestFlight, the watch app is offered on the paired watch
in the iPhone's Watch app. Nothing is set up on the watch itself: it
has no hub, no token and no settings of its own.

## Settings

On the iPhone, *Settings → watch*:

| Setting | Meaning |
|---|---|
| the watch may answer and type | Off by default: the watch only reads. On, the gate lets answers, keys and lines from the watch through. |
| ask Claude for brief answers from the watch | A line the watch sends to a Claude Code pane carries the wish for a brief answer, on a host that lists `brief`. On by default. |

*show the pane's text in a notification*, under *attention*, also puts
the notice's text on the watch's board; off, the board has the kind and
the name only.

## Security

- **The gate** (`WatchGate`, on the phone): every write needs the
  owner's *the watch may answer and type* (off by default), the pane in
  the current listing and writable, a key from the watch's short
  whitelist or an answer the listing offers, room under the limit (one
  write a second, ten a minute), and an id not seen before (a repeat
  gets the first answer and writes nothing). A text is cleaned as the
  phone cleans its own. Reading needs only that the pane is listed.
- The watch has no token to lose. What it keeps is the board (names,
  states, and notice text only if the owner switched that on), in its
  app group's preferences for its widgets.
- Messages are read defensively on both ends: a size cap, typed fields,
  anything else dropped.
- A double tap never sends: it opens the menu.

Tests: `WatchGateTests`, `WireTests`, `BoardTests`, `ClaudeLensTests`.

## Not verified

A paired real watch, the wrist's double tap, a complication on a real
face, the Smart Stack's lifting, and how soon watchOS delivers a message
to a sleeping iPhone app can only be seen on the owner's devices.
Not built: the microphone clip (the system's dictation in *type…* is the
plan's answer), and standing alone without the phone.
