# Mail: a pane's mail, and the messages between panes

Panes write and mail to one another through the hub (`muxway mail`, an
agent's MCP tool; see the core's
[mail](https://github.com/notmarkopadjen/muxway/blob/main/docs/features/mail.md)
and [talk](https://github.com/notmarkopadjen/muxway/blob/main/docs/features/talk.md)).
A mail is held on the host for the pane's process and never typed. The
app shows that traffic and lets the owner mail a pane's process. Parity
with the core's web client (`docs/ui-guideline.md` §1.6 *messages*,
*the mail window*, *mail the open pane*), less what is listed under *Not
built yet*.

- `✉ n` after a pane's name, in the list and the strip, counts the
  unread mail its process holds.
- Panes that wrote or mailed to each other lately form a **group**: a
  rule in the talk hue at the leading edge ties their rows together in
  the list, and their tabs in the strip.

## The Mail section

The section bar's *Mail* is the talk feed of every hub as one
list (`GET /v1/talk?limit=100` of each), oldest at the top: who wrote to
whom by the panes' names (as their tabs show them; a pane that moved is
found by its id, one not listed by its address), how long ago, and the
first 200 characters.

```
─ 3 messages ─────────────────────────────────
build → review                              3m
run the tests on the branch and tell me what fails
review → build                              2m
tests green, two warnings in the log
alice → review                             12s
ok, go ahead
```

- Its cell counts the entries not looked at yet, as `[3]`, spoken as
  "3 new". While the section is in front the feed is asked for every
  five seconds and what it shows counts as looked at; *Mark all seen* in the bar
  marks everything seen. The mark of the newest entry seen is kept per
  hub in the preferences, so it survives a restart.
- A tap on an entry opens its panes side by side (the one pane when a
  client wrote to it).
- The feed also comes with every listing, so the count is as live as
  the list. No message is a notification.

## A pane's mail sheet

*Mail* in the pane's menu (a row or a tab held) or in the pane view's
bar, on a host that keeps mail, opens a system sheet:

```
┌─ Mail · review ─────────────────────── Close ┐
│ ← build                                   3m │
│   run the tests on the branch and tell me    │
│   what fails                                 │
│ → build                                   2m │
│   tests green, two warnings in the log       │
│ ← alice                                  12s │
│   ok, go ahead                               │
├──────────────────────────────────────────────┤
│ [mail to review                    ] [mail]  │
└──────────────────────────────────────────────┘
```

- **The rows**, merged by time, oldest at the top: `←` every mail in
  the pane's mailbox (`GET /v1/panes/{address}/mail`), with the sender's
  name, or the token's name for a client that is not a pane; `→` every
  mail the pane sent, from the feed, with its first 200 characters
  marked `…` where the recipient's mailbox was not read. Mail is text:
  nothing in it is markup and no link is made of anything.
- **The line**, for a pane this token may write: 1 to 4000 characters,
  `[mail]` posts `{"text"}` to the pane's mailbox with no origin. The
  owner is not a pane, so the process reads it as from a client and
  answers with `muxway client mail`. The hub's refusal shows above the
  line. Nothing is typed into any pane.
- **Reading takes nothing.** The `✉ n` stands until the process reads
  its mail; marking mail read, or deleting it, is the process's own.
- While open the sheet asks the pane's mailbox every five seconds.

```mermaid
sequenceDiagram
    participant A as App
    participant H as Hub
    A->>H: GET /v1/talk?limit=100 (with each listing, every 5 s while Mail is in front)
    H-->>A: entries
    A->>H: GET /v1/panes/alice-laptop/work/1.0/mail (every 5 s while the sheet is open)
    H-->>A: letters
    A->>H: POST /v1/panes/alice-laptop/work/1.0/mail {"text": "…"}
    H-->>A: 201 {mail: {id}}
    A->>H: GET …/mail, GET /v1/talk
```

```mermaid
stateDiagram-v2
    [*] --> closed
    closed --> section: Mail in the section bar
    closed --> sheet: Mail in a pane's menu or the pane view's bar
    section --> view: a tap on an entry (its panes side by side)
    sheet --> sheet: a mail sent (the row appears)
    sheet --> closed: Close
```

## Not built yet

Against the Android client: `✉ n` is not a tap target of its own (the
sheet opens from the menu); the sheet has no picker to mail a partner
and no *mail back*; a mail in the feed does not open the sheet with
that mail framed; replies are not indented under what they answer; and
a partner's mailbox is read only when its own sheet was opened.

## Security considerations

- **What is shown.** The sheet shows mail text to whoever may read the
  pane, which `GET /v1/panes/{address}/mail` allows already; the feed's
  excerpt is given by the hub only where the token reads both panes.
  Nothing reaches the phone that it could not get otherwise. An entry's
  ends are drawn only when their addresses fit the grammar.
- **Sending** needs the write grant on the pane and the pane marked for
  writing; the line is there only for a writable pane, and the hub
  checks again. The body is `{"text"}` alone: a mail from the phone
  carries no origin.
- **Hostile text.** Mail is written by agents. It is drawn as text,
  never as markup, with no link detection; control characters are
  removed, a mail is cut at 4000 characters and an excerpt at 200, and
  no more than 200 mails or 100 entries are kept. What is typed is
  cleaned and capped here and checked again by the hub. A mail is text
  for a program to read, not keys: it cannot type into the pane.
- **Nothing is logged** on the phone, and nothing of any mail is
  stored: the only mark kept is the sequence number of the newest feed
  entry looked at, per hub.

Tests: `MailRowsTests`, `FeedTests`, `GroupsTests`,
`E2ETests.testS34_mailNeedsAWriteGrantSaneTextAndAMailboxOneMayRead`,
`testS34b_aReadOnlyPaneTakesNoMailEvenWithAWriteGrant`,
`testF35_theMailSheetsRowsMergeTheMailboxAndTheFeedAndTheProcessReadsItsMail`.
