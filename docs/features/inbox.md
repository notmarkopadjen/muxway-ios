# The inbox: everything that waits for you, across hosts and hubs

A pane that needs its owner carries `attention` in the listing: a
question, a permission, idle or done (see
[notifications](notifications.md)). With a few agents on a few machines
the question is not "does this pane wait" but "what waits, and which
first". The inbox is that list, the web's inbox window as a section of
its own.

```
─ 2 waiting ──────────────────────────────────
┌────────────────────────────────────────────┐
│ [?] alice-laptop/work/1.0               3m │
│ QUESTION · DEPLOY                          │
│ deploy to staging?                         │
│ [yes] [no] [open] [later]                  │
└────────────────────────────────────────────┘
┌────────────────────────────────────────────┐
│ [✓] build-box/work/0.0                 12s │
│ DONE · CLAUDE                              │
│ [open] [later]                             │
└────────────────────────────────────────────┘
┆ [☾] build-box/logs/0.0                  1h ┆
┆ WAITING · TAIL                             ┆
┆ [open] [wake]                              ┆
```

## What it does

- **The count.** The *Inbox* cell of the section bar carries the number
  of panes that wait and are not parked, as `[2]`; VoiceOver reads it as
  "2 waiting". It is gone when nothing waits.
- **The rows.** One per waiting pane, on every hub, oldest first: the
  lens's glyph, the place `host/session/window.pane`, how long it has
  waited (`12s`, `3m`, `2h`, `1d`), then the kind and the pane's name,
  and the notice's text. A waiting row is framed in the theme's
  `bright`. After every awake row come the panes parked for later,
  oldest parking first, dashed and dim, with `☾`.
- **A question** asked with `muxway ask` has its fixed answers as
  buttons in the row, for a pane this token may write: a tap answers
  (see [notifications](notifications.md#questions-with-fixed-answers)).
- **What it reads.** The inbox is the listing's own waiting and parked
  panes (`Inbox.waiting`), so it is as current as the list, which the
  hub's events keep current, and costs no request of its own. Pull down
  or *Refresh* in the bar lists every hub again.

```mermaid
sequenceDiagram
    participant P as muxway ask (in the pane)
    participant H as Hub
    participant A as App
    P->>H: question, choices [yes, no]
    A->>H: GET /v1/events?wait=30 (held)
    H-->>A: event
    A->>H: GET /v1/panes
    A->>A: Inbox: ? question · deploy [yes] [no]
    A->>H: POST /v1/panes/alice-laptop/work/1.0/answer {"choice":"yes"}
    H-->>A: 204
    A->>H: GET /v1/panes
```

## Using it

- The section bar's *Inbox* opens it.
- `[open]` opens the pane in the pane view. `[later]` parks it and
  `[wake]` brings a parked one back, for a writable pane on a host that
  parks panes.
- *Open the oldest* in the bar opens the oldest row that is not parked,
  the web's `o`;
  it is disabled when every row is parked.
- Empty, it says *nothing waits*.

The host's *file* inbox, where a file sent to a pane lands, is another
thing with the same name; this client does not send files yet (see
[attachments](attachments.md)).

## Security considerations

- The inbox shows exactly what the token's read grants show in
  `GET /v1/panes`, sorted; each hub is asked with its own token, and a
  pane the token may not read is neither listed nor counted.
- An answer is sent only for a writable pane and only when it is one of
  the choices the listing carries for that pane; anything else is
  refused here, before a request. A list of choices outside the
  protocol's limits (two to eight, 40 characters, no `|`) draws no
  button. The hub and the host check the grant and the choice again. An
  answer that arrives after the question ended is the hub's `409`, shown
  as *Nothing waits there any more*.
- Text from the listing is shown as text, cleaned of control
  characters.

Tests: `InboxTests`, `ModelTests.testAnAnswerMustBeOneTheListingOffers`,
`RulesTests.testAChoiceListBeyondTheLimitsDrawsNoButton`,
`E2ETests.testF27_aQuestionsChoicesRideTheEventsTheInboxComesOldestFirstAndTheGateAnswersOnlyWhatWasOffered`,
`FlowTests.testTheInboxAnswersAQuestionAndParksAPane`.
