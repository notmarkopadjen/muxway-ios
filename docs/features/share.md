# Sharing a pane

*Share* in a writable pane's menu makes a read-only link to that one
pane for a browser, with a password and a lifetime.

- The lifetime is one hour, a day or a week. A password is suggested
  and can be changed: 8 to 64 printable characters.
- The link and the password are shown **once**, with the link as a code
  to scan and the system's share sheet to send it. The password is not
  in the link.
- Live shares of the pane are listed below, with how many watch, and
  *Revoke*. A tile's header shows `⇗ n` while the pane is shared.
- A hub older than shares hides the entry.

Requests: `GET /v1/shares`, `POST /v1/panes/{address}/shares` with
`{"ttl", "password"}`, `DELETE /v1/shares/{id}`.

## Security

A share reads one pane and types nothing. The lifetime and the password
are checked here before a request and again by the hub. The password
and the link are held in memory for the sheet and written nowhere.

Tests: `SharesTests`.
