# The admin section

*Settings → admin*, shown for a hub whose token carries the admin
grant. It lists who is connected (browser sessions and bearer clients,
with *end* for a browser session) and the hub's last 200 log lines,
warnings in the alert colour.

Requests: `GET /v1/me`, `GET /v1/admin/overview`, `GET
/v1/admin/log?limit=200`, `DELETE /v1/admin/sessions/{id}`.

Minting and revoking tokens stays on the web client and the command
line.

## Security

The section exists only when the hub says the token is an admin's. Log
lines and client labels are cleaned of control characters before they
are drawn. Nothing of the log is kept after the page is left.
