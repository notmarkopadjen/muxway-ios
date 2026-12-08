# Mail and messages

Panes write and mail to one another through the hub (`muxway mail`, an
agent's MCP tool). The app shows that traffic and lets the owner write
to a pane's process.

- **The *Mail* section** is the talk feed of every hub, newest first:
  who wrote to whom, how long ago, and the first 200 characters. Its
  cell counts the entries not yet looked at; opening the section marks
  them seen. A tap on an entry opens its panes side by side.
- **A pane's mail sheet** (*Mail* in the pane's menu or the bar) lists
  what was mailed to the pane's process and what it sent, and has a
  line to mail it: 1 to 4000 characters, from the owner, no origin.
- `✉ n` after a pane's name counts its unread mail; a rule in the talk
  hue ties the panes of a group together in the list and the strip.

```mermaid
sequenceDiagram
    participant A as App
    participant H as Hub
    A->>H: GET /v1/talk?limit=100 (with each listing; every 5 s while Mail is in front)
    H-->>A: entries
    A->>H: GET /v1/panes/alice-laptop/work/1.0/mail (every 5 s while the sheet is open)
    A->>H: POST /v1/panes/alice-laptop/work/1.0/mail {"text": "…"}
    H-->>A: 201 {mail: {id}}
```

## Security

A mail is text for a program to read, not keys: it cannot type into the
pane. It is cleaned of control characters and capped here and checked
again by the hub. Only a pane the token may write can be mailed. An
entry's ends are drawn only when their addresses fit the grammar.

Tests: `MailRowsTests`, `FeedTests`, `GroupsTests`.
