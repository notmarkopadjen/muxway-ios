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

## Later

*Later* parks a pane: the fourth state of the lens. A parked pane leaves
the strip and the notifications, sits in the list's *later* group and
the chips above the line, and is the last in the inbox. *Wake* brings it
back. The mark is the host's, so every client sees it.

## Security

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
`testOutsideAnswersInOneRule`.

Not verified on a device: the Lock Screen, the banner while another app
is in front, the background refresh's timing. The simulator runs the
same code; the owner's phone is where it is seen.
