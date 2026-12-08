# Pane names

A writable pane on a host that names panes can be given a name (*Rename*
in its menu). What is typed becomes lower case, a blank or `_` becomes
`-`, anything else outside `a-z 0-9 -` is dropped, 32 at most
(`Lens.aliasOf`); an empty name takes the name away. The name is the
host's, so every client shows it, and it leads everywhere: the list, the
strip, a tile's header, a notification.

Request: `POST /v1/panes/{address}/alias` with `{"alias"}`.

A tile's header also shows the last segment of the pane's directory,
when the host gives it, and the directory's colour mark `▌`: one of the
guideline's twelve colours, by the hub's pins or else by a hash of the
path (`Colours`).

## Security

A name is checked against the hub's grammar before it is sent; the hub
refuses a name another pane of the host has. A name from a hub is shown
as text and cannot carry a control character.

Tests: `LensTests`, `ColoursTests`.
