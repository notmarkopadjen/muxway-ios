# Feature: the iPhone widget and the Siri actions

> Plan of 2026-12-09, from `docs/templates/feature.md`. **Approved as
> written by the owner on 2026-12-09**, the six questions of 2.5 as
> recommended. Marks as in the founding plan: [V] read
> in Apple's own pages, [M] from memory of the SDK, [R] reported by
> others and not yet seen in the SDK on the Mac, [?] not known.

## 1. Goal

The owner sets iPhone Duo down like a tent, or wears an earbud, and does
something else. Two things are wanted from the phone without opening the
app:

- **to see** what waits: a widget on the Home Screen, the Lock Screen
  and in StandBy (on Duo: the tent pose's outer display and the book
  pose's inner one [R]);
- **to ask and to answer by voice**: "Hey Siri, ask muxway what's
  waiting", "…how is deploy", "…answer deploy with yes". On iOS the
  system's assistant is the wake word; the app has none of its own.

Out of scope, each named so that nobody expects it here:

- **Being told.** Neither a widget nor Siri lets the app speak first,
  and a suspended app follows nothing. That is push (core #464) with
  its own plan; this plan is honest about how old its board is until
  then (2.2).
- A wake word or an open microphone of the app's own. Not on iOS.
- The concierge (*tell the concierge …*, core #439) and a pane's last
  answer (core #437): two more actions once the core has them.
- Typing free text into a pane by voice. A pane is a shell; that is a
  decision of its own.
- A Live Activity (it needs push), answering from the widget, and the
  system's index (Spotlight) holding pane names.

## 2. Design

### 2.1 What is added

| Part | Where | What |
|---|---|---|
| `Glance` | `MuxwayProtocol` (Linux-tested) | The summary and the words of a board (`?2`, *2 waiting of 5*), moved out of the watch's widgets so both platforms say the same |
| `Asked` | `MuxwayClient` (Linux-tested) | The pure rules of the voice actions: which rows a spoken name means, which listed choice a spoken word means, what is said for the board and for one pane (built on `Speech.line` and `Speech.plain`, which exist and are unused) |
| `WriteLimit` | `MuxwayProtocol` | One write a second, ten a minute: taken out of `WatchGate` so the voice answer is under the same limit |
| `BoardStore` | `App/Shared` (moved from `App/MuxwayWatch`) | The last board in the app group's preferences; now written by the iPhone app too |
| `MuxwayWidgets` | new iOS app extension | The widget: `systemSmall` (StandBy shows this family), `systemMedium`, and the Lock Screen's `accessoryRectangular`, `accessoryCircular`, `accessoryInline` |
| `Intents.swift` | the iPhone app target | `PaneEntity`, its query, four intents, the spoken phrases. They run in the app's process, so they use the one `AppModel` |
| Settings → *Siri and widgets* | the app | Three switches (2.4) |

The widget extension links `MuxwayProtocol` and WidgetKit alone. It has
no Keychain access group, makes no request and holds no token: like the
watch, it draws what the app saved.

### 2.2 The board the widget draws, and how old it is

After every listing the app already hands the board to the watch
(`WatchBridge.listed`). The same moment it saves it for the widget and,
when it differs from what was saved, asks WidgetKit to reload.

```mermaid
sequenceDiagram
    participant H as Hub
    participant A as App (open, or in its grace, or woken for a refresh)
    participant S as App group: board, theme
    participant W as Widget extension
    participant D as Home Screen, Lock Screen, StandBy
    A->>H: GET /v1/hosts, /v1/panes
    H-->>A: listing
    A->>S: Board.rank(...).json(), the theme's name
    A->>W: reload timelines (only when the rows changed)
    W->>S: read
    W-->>D: entry now, and an entry "stale" at board time + 10 min
    D->>A: a tap: muxway://open?pane=<key> (validated as every link)
```

**Until there is push the widget is current only while the app is, or
was a moment ago.** A phone left in the tent pose with the app
suspended shows a board that ages, says **stale** after ten minutes
(`Board.staleSeconds`, as on the watch) and is renewed when iOS grants
a background refresh. The widget never shows an old count as current,
and Settings says this in words. With push the same widget becomes
live; nothing here needs to change for that.

A second limit, found while reading the code: the token is readable
only while the device is unlocked (`Vault`), so an app that iOS
**relaunches** while the phone is locked cannot list at all. That is
the rule of AGENTS.md section 2 and stays (question 3).

### 2.3 What the widget shows

- **Small** (and so StandBy): the heading `muxway` in the pixel font,
  the summary large (`?2`, `⟳1`, `✓`), the words under it, then as many
  of the top rows as fit: the lens's glyph and the name.
- **Medium:** the summary at the left, up to four rows at the right:
  glyph, name with `✉ n`, the state's word; with *notification text*
  on, a waiting row's text.
- **Lock Screen:** the watch's three views, shared.
- A problem takes the first line, in the watch's words: *no board yet*,
  *paused*, *stale*. No hub: *connect a hub*.
- The theme's background, ink and `bright` for a waiting row; monospace;
  box rules. The widget's outer shape and StandBy's night tint are the
  system's and are not bent: where the system recolours, the glyph and
  the word carry the meaning, as on a watch face.
- Pane names and text are marked privacy-sensitive, so the system's own
  redaction on a locked device applies where the owner chose it.
- A tap opens the pane (`muxway://open?pane=`), a tap elsewhere the
  app. No button writes.

### 2.4 The Siri actions

| Action | Spoken as | Reads or writes | Locked phone |
|---|---|---|---|
| *What's waiting* | "ask muxway what's waiting" | reads | allowed; from the saved board |
| *Pane status* | "ask muxway how ‹pane› is" | reads | allowed; from the saved board |
| *Open pane* | "open ‹pane› in muxway" | opens the app | asks for the unlock |
| *Answer* | "answer ‹pane› with ‹choice› in muxway" | **writes** | refused until unlocked |

```mermaid
sequenceDiagram
    participant O as Owner
    participant S as Siri
    participant I as Intent (in the app's process)
    participant M as AppModel
    participant H as Hub
    O->>S: "answer deploy with yes in muxway"
    S->>I: PaneQuery "deploy"
    I-->>S: the rows that name fits (one, or Siri asks which)
    S->>I: choices of that pane (from the listing, nothing else is offered)
    S->>I: perform (device unlocked: the system's policy)
    I->>I: Siri on? Siri may answer? under the limit?
    I->>O: "Answer deploy with yes?" (always asked)
    O-->>I: yes
    I->>M: answerFromOutside(key, "yes")
    M->>H: GET /v1/panes
    M->>M: listed? writable? a question offering "yes"?
    alt all three
        M->>H: POST /v1/panes/…/answer {"choice":"yes"}
        I-->>S: "Answered yes"
    else
        I-->>S: "Nothing waits there any more"
    end
```

- **A pane is an entity**: its id is the pane's key, its name the one
  the list shows. The query answers from the saved board, so resolving
  a name makes no request. A spoken name fits a row exactly, else
  without case, else as a prefix; more than one row is handed back for
  Siri to ask which.
- **Reads.** Unlocked, the app lists first if its listing is older than
  ten seconds (as for the watch). Locked, or without a connection, the
  answer comes from the saved board and **says its age** ("as of four
  minutes ago"); a stale board is said to be stale and nothing else.
  At most four panes are named, the rest counted (`Speech.maxNew`).
- **The write** goes through `answerFromOutside`, the check a
  notification's action already passes, after the system's unlock, the
  owner's switch, the limit and a spoken confirmation.
- **What is said** is cleaned and capped by `Speech.plain`: a pane's
  name or a notice's text is hostile until then.
- **Settings → Siri and widgets**: *Siri and Shortcuts may read the
  panes* (off), *Siri may answer a question* (off, needs the first),
  and the widget's line about its age. *Notification text* already
  decides whether a notice's text leaves the app, and decides it here.
- **Phrases.** The actions are offered through the system's app
  shortcuts [M], which need the app's name in the phrase. iOS 27.3 is
  reported [R] to let Siri pick a marked action from free speech
  (`@AppIntent(.tool)`), for development builds now and the App Store
  in spring 2027. Step 7 reads the SDK on the Mac; the marking is added
  only if it is there and is written down either way.

### 2.5 Questions for the owner

A recommendation for each.

1. **Siri is off until switched on.** Recommended: yes. With it off the
   query returns nothing, so no pane name reaches the system.
2. **Answering by voice**: its own switch, off, and always confirmed
   aloud. Recommended: yes; speech is misheard.
3. **A locked phone.** Recommended: reads from the saved board with its
   age; the Keychain rule stays. The alternative (a token readable
   after the first unlock, so a locked phone can list) weakens section
   2 and would be decided with push, which needs the same.
4. **Pane names on the Lock Screen and in StandBy.** Recommended: shown,
   as a notification's title already shows them; a notice's text only
   with *notification text*.
5. **The widget fetches nothing itself.** Recommended: yes. A widget
   that lists would need the token in a shared Keychain group.
6. **The 27.3 marking**: only if the Mac's SDK has it. Recommended: yes.

## 3. Protocol and API changes

None. Only `GET /v1/hosts`, `GET /v1/panes` and `POST
/v1/panes/{id}/answer` are used, as today.

The core's `docs/ui-guideline.md` §3.3 (iOS only) gains two rows, in a
pull request to the core that merges before this one: the widget on the
Home Screen, the Lock Screen and in StandBy; and the Siri actions with
their four names.

## 4. Security analysis

- **What an attacker gains.** Someone within earshot of an unlocked
  phone could answer a question with one of its listed choices, if the
  owner switched that on, after a spoken confirmation. Someone who sees
  the locked phone reads pane names and states, as from a notification.
  Nothing else: no text, no key, no read of a pane's screen.
- **Authorisation.** No new grant. A read needs the token's read grant,
  an answer its write grant; the hub refuses as it always does. On the
  phone a voice answer passes, in order: the system's unlock
  (`authenticationPolicy`), *Siri may read*, *Siri may answer*,
  `WriteLimit`, the confirmation, `Outside.mayAnswer` on a fresh
  listing.
- **Input across a boundary.** A spoken pane name and choice arrive as
  strings from the system: the name only selects among listed rows, the
  choice must equal a choice the listing carries (`Input.isChoice`,
  then `mayAnswer`). A pane key from Shortcuts or the widget's link is
  checked by `Keys.valid` and must be listed. Pane names and notice
  text from a hub pass `Speech.plain` before they are spoken and are
  drawn as text in the widget.
- **What leaves the app.** To the app group (readable by the widget, in
  preferences): the board the watch already gets and the theme's name;
  cleared when the last hub is removed. To Siri and Shortcuts, only
  with the switch on: pane names, states, kinds, choices, and a
  notice's text only with *notification text*. Siri may process what it
  is given off the device; Settings says so beside the switch.
- **The token** stays in the Keychain, this device only. It is never in
  the app group, a timeline, an entity, a dialog or a donation; a test
  searches for it.
- **Logging.** Nothing new is logged. No intent logs its parameters.
- **Dependencies.** None. App Intents and WidgetKit are the system's.

## 5. Privacy check

Fixtures, placeholders and screenshots use the family's synthetic names
(`alice-laptop`, `deploy`, `shop`). The app group and the bundle
identifiers are the placeholders of `Config/Base.xcconfig`; the new
entitlements files hold `$(MUXWAY_APP_GROUP)` and nothing of an Apple
account. Screenshots come from the simulator against the fixture.

## 6. Test plan

| # | Test | Kind | Expected |
|---|------|------|----------|
| 1 | Every intent with *Siri may read* off; the query with it off | unit (hosted in the app) | refusal in words; no request; the query is empty |
| 2 | *Answer* with *Siri may answer* off; for an unlisted pane, a read-only pane, a choice not offered, a question answered meanwhile | unit, model | no request to the hub; `Outside`'s words |
| 3 | *Answer* declares the unlock policy; *Open* too | unit | the static policy is the one that needs the device unlocked |
| 4 | Eleven answers in a minute; two within a second | unit (`WriteLimit`) | the eleventh and the second refused |
| 5 | A read-only token answers by voice; a token of one host names another's pane | e2e-security, throwaway hub | refused on the phone, and by the hub when the phone's check is bypassed |
| 6 | Hostile names and text: control characters, escapes, direction marks, 10 kB, a name equal to a phrase | unit (`Asked`) | cleaned, capped, never an action |
| 7 | A pane key outside the grammar into an entity id and into the widget's link | unit | no entity; nothing opens |
| 8 | The app group's preferences, the widget's timeline entries, every dialog and entity after a run | unit, and the run's secret search | the token appears in none |
| 9 | The board is cleared when the last hub is removed | model | the widget reads *connect a hub* |
| 10 | `Glance`: summary and words for waiting, working, quiet, one pane, none; the watch's cases unchanged | unit | as the watch showed them |
| 11 | `Asked`: exact, caseless and prefix names; two fits; none; the age in words; four named and the rest counted; a stale board | unit | as written in 2.4 |
| 12 | Reads against the fixture: unlocked lists first; without a connection the saved board with its age | model | the words of 2.4 |
| 13 | The timeline: an entry now and one at the stale moment; a problem entry | unit | two entries; the second says *stale* |
| 14 | The widget's views rendered in amber, green and paper, small and medium, with a waiting pane, quiet, stale, no hub | UI (rendered in the test bundle): `widget-small-*`, `widget-medium-*` | as drawn; contrast pairs are the theme's tested ones |
| 15 | The widget's link opens its pane | UI: `widget-open` | the pane in front |
| 16 | Settings: the three switches, VoiceOver labels, the largest text size | UI: `settings-siri` | as drawn |
| 17 | By hand on the device, written into the run's issue: StandBy in the tent and the book pose, night tint, a locked phone; each action spoken to Siri, locked and unlocked; the confirmation | hand | seen, or what was seen instead |

Not possible on the Mac, and said so in the pull request: the Duo
simulator has no StandBy and debugs no extension [V], so 14 and 15 run
on the plain iPhone simulator; Siri cannot be driven by a script, so
the intents are called directly and 17 is the only test of the voice.

## 7. Documentation

- `docs/features/widget.md` and `docs/features/siri.md`: new, each with
  its diagram and security section.
- `docs/features/ear.md`: what the ear is on iOS now (asked through
  Siri) and what still waits for push.
- `docs/features/duo.md`: StandBy in the two poses, as seen on the
  device. `docs/features/watch.md`: `Glance` is shared.
- `docs/ARCHITECTURE.md`: the new target, `App/Shared`, the app group
  on the phone. `docs/testing.md`: the rendered-widget screenshots.
- The founding plan's 2.5 table: a line pointing here.
- Core: `docs/ui-guideline.md` §3.3 (section 3).

## 8. Implementation steps

Its own branch and pull request; unbuilt until a macOS run has built
it, and the pull request says so.

1. `Glance` in the package with its tests; the watch's widgets use it.
2. `WriteLimit` out of `WatchGate`, the gate's tests unchanged.
3. `BoardStore` to `App/Shared`; the app group on the iPhone app; the
   app saves and clears the board. First Mac run: does an unsigned
   simulator build share the group's preferences [?]. If not, stop and
   say so.
4. The `MuxwayWidgets` target: small and medium, then the Lock Screen
   families; reload on change; the rendered screenshots.
5. `Asked` in the package with its tests.
6. Settings → *Siri and widgets*; the three settings stored.
7. Read the App Intents SDK on the Mac and write down what it has.
   `PaneEntity`, the query, the two reads, the phrases.
8. *Open pane* and *Answer*, with the policy, the limit and the
   confirmation.
9. The 27.3 marking, if step 7 found it.
10. Docs, the core's guideline pull request, the end-to-end run and its
    issue, the hand checks on the device.

---

## Review (after implementation)

**State on 2026-12-10: every step is done.** The app, the watch app and
both widget extensions build on the owner's Mac (Xcode 27.2, and the
27.3 beta for the poses) and on the hosted runner; build 0.1.1 (29)
went to TestFlight, and the owner tried the widget and Siri on the
device ("It works", 2026-12-10).

Deviations from the plan, and what was found on the way:

- **The answer's phrase.** A spoken phrase carries one parameter, so
  "answer ‹pane› with ‹choice›" is "answer ‹pane› in muxway" and Siri
  asks for the answer next, offering the question's own.
- **Step 7, the SDK read on the Mac.** The first build took the
  intents as written, with one deprecation: the confirmation is now
  `requestConfirmation(conditions:actionName:dialog:)` with the action
  *Send*. **Step 9 does not apply:** the 27.3 beta's App Intents has no
  tool marking.
- **The app's name, spoken.** Siri did not write "muxway" down as one
  word, so no phrase matched on the owner's phone. The app declares
  three other names, *Max Way*, *Mux Way* and *Mux*
  (`INAlternativeAppNames`); with them the phrases are heard.
- **Test 5** (a read-only token and another host's pane, against the
  throwaway hub) has no new end-to-end case: a voice answer reaches the
  hub only through `answerFromOutside` and `Api.answer`, which s2 and
  s3 already cover there. The phone's own refusals are unit and model
  tests.
- **Test 15** (the widget's link opens its pane) is a hosted unit test
  through `AppModel.openLink`, not a UI test: nothing in the suite
  opens a URL from outside the app.
- **A read-only pane is refused before the confirmation**, not only
  after it: nobody is asked to confirm what cannot be sent.
- **Found: an app started on a locked phone stayed without its hubs.**
  `AppModel` read the tokens once, when it was made; iOS starts the app
  in the background (a refresh, now also an action of Siri) while the
  Keychain is locked, and the app then showed no hub until it was
  killed. `start()` and a voice question now look for the tokens again.
- **Removing a hub and changing the theme now tell the surfaces outside
  the app** (`onListed`): the widget, and with it the watch and the
  notifications, which before kept a removed hub's panes until the next
  listing.
- **Signing.** The archive has a fourth identifier
  (`<identifier>.widgets`) and the iPhone app gains the App Groups
  capability. The TestFlight job's automatic signing registered both
  with the key it had.
- The core's `docs/ui-guideline.md` has its two rows (core #490,
  merged).

- [x] Diff matches the plan, deviations explained here
- [x] Security rules (AGENTS.md section 2) hold
- [x] Privacy check passed: `scripts/prepush-check.sh` clean and diff read
- [x] Docs and diagrams updated

## Test run

[#18](https://github.com/notmarkopadjen/muxway-ios/issues/18): run
`20261210-012238-49d12be`, **failed**, 1156 tests, 8 not ok. This
feature's tests passed wherever they ran (`VoiceTests`, `WidgetTests`,
the settings test on the iPhone and in the three Duo configurations).
What failed is the wheel, direct typing and two-tiles tests in the
Duo's poses and one console check on the open Duo, in code this change
does not touch; five of them fail the same way on `main` at `968f917`
([#19](https://github.com/notmarkopadjen/muxway-ios/issues/19)). The
owner merged #16 with that run red, knowing it (2026-12-10).
