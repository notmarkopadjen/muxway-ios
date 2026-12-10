# The iPhone widget

**Unbuilt: written on a machine without Xcode. Not yet seen in a
simulator or on a device.** This page is changed when a macOS run has
built it and when the owner has looked at it in StandBy.

A widget that shows what waits, without opening the app: on the Home
Screen, on the Lock Screen and in StandBy. On iPhone Duo StandBy is the
display that faces the owner when the phone is set down partly folded
(the outer one like a tent, the inner one like a book); that this works
without a charger and shows widgets of other makers is reported, not yet
seen here.

## What it shows

| Family | Where | What |
|---|---|---|
| small | Home Screen, **StandBy** | the heading, the summary (`?2`, `⟳1`, `✓`), its words (*2 waiting of 5*), the top three rows: glyph and name |
| medium | Home Screen | the summary at the left; four rows at the right with the state's word; with *notification text* on, a waiting row's text |
| rectangular | Lock Screen | the top three rows (the watch's view) |
| circular, inline | Lock Screen | the summary as a gauge, or one line |

The rows are ranked as every client ranks them (`Board.rank`): what has
waited longest is first. A waiting row is in the theme's `bright`, a
working one in its ink, a quiet or parked one dim. Where the system
recolours a widget (StandBy at night, a tinted Home Screen, the Lock
Screen) the glyph and the word carry the meaning. The widget's outer
shape is the system's.

A problem takes the words: **connect a hub**, **no board yet**,
**paused**, **stale**. The summary is then `–`: an old count is never
shown as current.

A tap on a row of the medium widget opens that pane; a tap on the small
one opens the pane that has waited longest, or the app when nothing
waits. The link is `muxway://open?pane=…`, checked as every link is.
**No button writes.**

## How old it is

**Until there is push the widget is current only while the app is open
or was a moment ago.** iOS runs nothing of a suspended app, so a phone
left in the tent pose shows a board that ages. It says **stale** after
ten minutes and is renewed when the app is opened or iOS grants it a
background refresh. With push
([core #464](https://github.com/notmarkopadjen/muxway/issues/464)) the
same widget becomes live. Settings says this beside the Siri switches.

```mermaid
sequenceDiagram
    participant H as Hub
    participant A as App (open, in its grace, or woken for a refresh)
    participant S as App group: board, theme, connected
    participant W as Widget extension
    participant D as Home Screen, Lock Screen, StandBy
    A->>H: GET /v1/hosts, /v1/panes
    H-->>A: listing
    A->>S: the ranked board, the theme's name
    A->>W: reload (the rows changed, or four minutes passed)
    W->>S: read
    W-->>D: an entry now, and an entry "stale" at board time + 10 min
    D->>A: a tap: muxway://open?pane=<key>
```

`WidgetBridge` in the app saves the board after every listing, beside
`Notifier` and `WatchBridge`. `Glance` (in `MuxwayProtocol`, tested on
Linux) gives the summary, the words and the problem, for this widget and
for the watch's complications alike.

## Security

- **The widget extension holds no token and makes no request.** It has
  no Keychain group and links only the protocol package's rules and
  WidgetKit. It draws what the app saved.
- **What is saved** in the app group's preferences is the board the
  watch already gets: pane names, states, kinds, a question's choices,
  and a notice's text only with *notification text* on. A test searches
  it for the token and the hub's address.
- **Removing the last hub clears it**, so nothing of a removed hub's
  panes stays on a Lock Screen.
- **A locked phone shows pane names**, as a notification's title does.
  Names and text are marked privacy-sensitive, so the system's own
  redaction applies where the owner chose it.
- **A tap cannot write.** It opens the app through the same link check
  as any link: the key's grammar, then that the pane is listed.
- Pane names come from a hub and are drawn as text, one line, cut by the
  system.

## Tests

`GlanceTests` (Linux): the summary, the words, each problem, the stale
moment. `WidgetTests` (hosted in the app, on the Mac): the timeline's
two entries, the link through the app's own check, a key outside the
grammar, the saved board without a token and cleared with the last hub,
and the widget drawn small and medium in amber, green and paper for a
waiting, a quiet, a stale and a hubless board (`widget-small-*`,
`widget-medium-*` among the run's screenshots).

Not tested by a machine: StandBy itself (the Duo simulator has none),
the night tint, the Lock Screen's redaction. They are the owner's to
look at on the device.
