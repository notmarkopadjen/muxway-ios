# The desk

A hub can keep a *desk*: which panes a client had open and how they
were arranged, so that another client can pick up where one left off.

- The list shows a desk row first under a hub that holds one: `desk · 2
  panes · row · by web`. A tap opens those panes as tiles, focused and
  arranged as the desk says.
- Half a second after the view changes here (the tiles, the focus, the
  arrangement, the shares) the focused tile's hub is told with `PUT
  /v1/desk`, unless it already has the same.
- A hub older than desks answers `404` and the row is hidden; a token
  that may not write one stops the writes.

Requests: `GET /v1/desk` with `If-None-Match`, with every listing and at
once on a `desk` event; `PUT /v1/desk`.

## Security

A desk names addresses; a pane is opened from one only when it is in
this token's own listing. A tree or shares that do not fit the rules
(`Desks.validTree`, `validWeights`) are dropped for the preset.

Tests: `DeskTests`.

Not built yet: following a desk another client changes while this view
is open (the Android client's half-minute rule).
