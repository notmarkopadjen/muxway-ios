# Notifications, and later

## What iOS allows

Android's client follows its hubs from a service that runs for hours.
iOS has no such thing: an app that is not in front runs for a moment and
then nothing of it runs. So this client tells the owner about a waiting
pane:

- **while it is open**, from the same long poll that keeps the list
  current;
- **for the moment iOS grants after it is left** (about half a minute);
- **when iOS wakes it for a background refresh**, which happens when
  the system chooses, often much later.

The moment after the app is left is a background task named
`muxway.follow` (`Notifier`, its bookkeeping in `Grace`). At most one is
open: leaving the app again while one is open asks for nothing more.
When iOS says the time is up, its expiration handler stops following
the hubs and ends the task before it returns, on the main thread; coming
back ends it and the hubs are followed on; every task begun is ended
exactly once, and a late handler of a task already ended does nothing.
The app does not wait for the handler: 25 s after it was left it stops
following and ends the task itself, under the half minute iOS grants and
under the 30 s after which UIKit warns that the task "was created over 30
seconds ago … this creates a risk of termination" (seen in the first
simulator run of this fix, where the handler never came: under XCUITest
the simulator let the app run on).
Before 2026-12-08 the handler only queued the work of ending it, and
the owner's device said in Xcode's console "Background task still not
ended after expiration handlers were called … This app will likely be
terminated by the system".

```mermaid
stateDiagram-v2
    [*] --> Front
    Front --> Grace: left (begin muxway.follow)
    Grace --> Grace: left again (nothing asked)
    Grace --> Front: back (end the task, follow on)
    Grace --> Away: 25 s, or the system's time is up (stop following, end the task)
    Away --> Front: back (follow again)
```

A question asked while the phone has been in a pocket for a while is
therefore **not heard** until the app is opened again. Settings says so
in these words. Matching Android needs push through Apple's servers,
sent by the hub: a change to the core with a plan of its own (the
founding plan's question 5), not part of this client yet.

## What a notification is

One per waiting pane, replaced when the pane's state changes and taken
away when it stops waiting. Title: the kind and the pane (`? question ·
deploy`). Text: the pane's place; the notice's own text only with *show
the pane's text in a notification* (off by default), and the system's
own preview setting still applies. The app icon's badge is the count.

Actions: **Open** first, then a question's answers.

```mermaid
sequenceDiagram
    participant N as Notification Centre
    participant A as App (woken)
    participant H as Hub
    N->>A: action "yes" (device unlocked)
    A->>H: GET /v1/panes
    A->>A: listed? writable? a question offering "yes"?
    alt all three
        A->>H: POST …/answer {"choice":"yes"}
    else
        A->>N: Nothing waits there any more
    end
```

## Using it

- *Settings → attention → notify when a pane waits* is on by default;
  iOS asks for the permission the first time a notice is to be posted.
- A tap on a notification, or *Open*, opens the pane. An answer from the
  notification needs the device unlocked; one that did not go is told
  in a notification of its own, in words.
- The pane in front has no banner: its tile says it already.
- Notifications are grouped per hub. *show the pane's text in a
  notification* adds what the pane said; it is off by default.

## Questions with fixed answers

An agent, or a script, asks from the pane with `muxway ask --text
"deploy to staging?" --choice yes --choice no`: the hub carries the question and its choices (two to
eight, 40 characters each, no `|`) in the pane's `attention` and in the
`question` event (see the core's
[notifications](https://github.com/notmarkopadjen/muxway/blob/main/docs/features/notifications.md)).
This client offers the choices as buttons in the inbox and under a
tile's header, as actions of the notification after *Open*, and in the
watch's reply menu. A tap sends `POST /v1/panes/{address}/answer` with
`{"choice"}`; the hub and the host check the grant and that the choice
is one the question offered, and the question ends. A read-only pane
shows the question and offers no answer.

## Later

*Later* parks a pane: the fourth state of the lens. A parked pane leaves
the strip and the notifications, sits in the list's *later* group and
the chips above the line, and is the last in the inbox. *Wake* brings it
back. The mark is the host's (`POST /v1/panes/{address}/later`, for a
writable pane on a host that says `later`), so every client sees it.

- A swipe left on a row, *Later* in the pane's menu, `[later]` in the
  inbox, `_` on a tile's header or *Later* in the bar parks it; a swipe on a
  parked row, *Wake*, `[wake]` or a tap on its chip wakes it.
- What waits underneath stays in the listing: woken, a waiting pane
  calls again.

```mermaid
sequenceDiagram
    participant O as owner
    participant M as AppModel
    participant H as hub
    O->>M: swipe left on the row: Later
    M->>H: POST /v1/panes/alice-laptop/work/1.0/later {"later": true}
    H-->>M: ok
    M->>H: GET /v1/hosts, GET /v1/panes
    M->>M: ☾ later: out of the strip, its notification taken away, last in the inbox
    O->>M: a tap on its chip: Wake
    M->>H: POST …/later {"later": false}
    M->>H: GET /v1/panes
```

## Security considerations

- A notification carries the pane's key and nothing else of the app's:
  no token, and the choices in it are not trusted when an action comes
  back. The hub is listed again and nothing is sent unless the pane is
  still listed, still writable and still offers that choice.
- An answer needs the device unlocked. *Open* is the first action, so a
  double tap on the watch, or a slip, opens and answers nothing.
- A Lock Screen and a wrist show the kind and the pane's name; the
  pane's text only if the owner switched it on.
- A read-only pane's notification has no answers.

Tests: `RulesTests` (one notice per waiting pane, none for a parked one,
no text unless asked, no answers for a read-only pane, only what changed
is posted), `ModelTests.testAnAnswerFromOutsideIsCheckedAgainstAFreshListing`,
`testOutsideAnswersInOneRule`. `GraceTests` (the background task: ended
in its expiration handler before it returns, the work stopped; ended at
its own limit, which coming back calls off; never two open; ended
exactly once across leaving and coming back; a late handler leaves a
newer task alone; a refused one stops the work), and the UI test
`testLeavingTheAppForLongerThanItsGraceAndComingBackStillFollows`, which
leaves the app for longer than the grace and comes back to an app that
was not ended and follows again; the run's console check (s18, see
[testing.md](../testing.md)) fails any configuration whose console says
the task was open past 30 s or after its handler.

Not verified on a device: the Lock Screen, the banner while another app
is in front, the background refresh's timing. The simulator runs the
same code; the owner's phone is where it is seen.
