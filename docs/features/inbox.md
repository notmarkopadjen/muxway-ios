# The inbox

*Inbox.* Every pane that waits for its owner, on every hub: a question,
a permission, an idle agent, a finished turn. Oldest first, the parked
ones last. Its cell in the section bar carries the count of what waits
and is not parked, as `[2]`; VoiceOver reads it as "2 waiting".

- A row says the kind and the pane, the place, how long, and the
  notice's text. A question asked with `muxway ask` has its fixed
  answers as buttons in the row: a tap answers.
- `[open]` opens the pane. `[later]` parks it and `[wake]` brings a
  parked one back, on a host that parks panes.
- `1` in the bar opens the oldest that is not parked.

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

The inbox is the listing's own waiting panes (`Inbox.waiting`), so it is
as current as the list and needs no request of its own.

## Security

An answer is sent only for a writable pane and only when it is one of
the choices the listing carries for that pane; anything else is refused
here, before a request. A list of choices outside the protocol's limits
(two to eight, 40 characters, no `|`) draws no button. An answer that
arrives after the question ended is the hub's `409`, shown as *Nothing
waits there any more*.

Tests: `InboxTests`, `ModelTests.testAnAnswerMustBeOneTheListingOffers`,
`RulesTests.testAChoiceListBeyondTheLimitsDrawsNoButton`,
`FlowTests.testTheInboxAnswersAQuestionAndParksAPane`.
