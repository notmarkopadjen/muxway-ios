# Feature: Siri hears a plain word for the app

> The owner's go-ahead of 2026-12-24 on issue #63 (*"yes, build it and
> open the pull request"*), which is this plan's approval. Follows
> `2026-12-09-standby-widget-and-siri.md`, whose actions it does not
> change.

## 1. Goal

The owner cannot ask Siri about a pane: *"she never understands "Mux".
Always converts to some phonebook entry or similiar. Can I ask
something basic, like "how are my sessions going"?"* And, of making a
personal shortcut by that name: *"I don't want to do it via shortcuts.
Just add it as a feature of the app."*

So the app ships sentences of plain words that need no setting up, and
a pane's name is matched as it is said aloud.

Out of scope: new actions (a status that names no pane, a reading of
every pane); a wake word; anything in the Shortcuts app.

## 2. Design

The system offers an app only phrases that carry the app's name. The
name may be any the app declares (`INAlternativeAppNames`). The app
declares **Sessions**, and each action gets phrases with
`my \(.applicationName)` where the word is said anyway: "How are my
sessions going".

```mermaid
sequenceDiagram
    participant O as Owner
    participant S as Siri
    participant I as Intent (in the app)
    O->>S: "How is web api two in my sessions"
    S->>S: "sessions" is one of the app's names: the phrase is the app's
    S->>S: "web api two" is another way pane web-api-2 is said
    S->>I: PaneStatusIntent(pane: web-api-2)
    I-->>S: "web-api-2 is working."
    O->>S: "Pane status in my sessions"
    S->>O: "Which pane?" (the listed panes)
    O->>S: "web api 2"
    S->>I: PaneQuery.entities(matching: "web api 2")
    I-->>S: web-api-2, heard the same
```

- **Phrases** (`MuxwayShortcuts`): five for *What's waiting*, four for
  *Pane status* (one without a pane, for which Siri asks), one each for
  *Open pane* and *Answer a pane*. The phrases around the old names
  stay.
- **A name as it is heard** (`Asked.heard`): folded as before, then
  letters apart from digits, and a number's word as its digits up to
  twenty. `Asked.rows` compares names this way.
- **The other ways a name is said** (`Asked.spoken`): the heard form
  and the one with its numbers as words, where they differ from the
  name. `PaneEntity` hands them to the system as synonyms.
- **The count.** The system counts a phrase once for every pane it is
  told of, 1000 at most. Nine phrases carry a pane and 64 panes are
  suggested: 576. A test holds the product under the limit.

An app may declare three alternative names: with a fourth the
simulator refuses to install it (`TooManyAlternativeAppNames`, found
by the first macOS run). *Mux Way* gave its place to *Sessions*; *Max
Way* and *Mux* stay.

Not in the issue's first draft and not built: a session's name as a
synonym. A row's name is the pane's tab name; there is no
`host:session` form to shorten.

## 3. Protocol and API changes

None. No request is added or changed.

## 4. Security analysis

- **What an attacker gains.** Nothing new. A sentence of plain words is
  easier to say by accident or within earshot; it reaches the same four
  actions behind the same switches, unlock policies and checks. A read
  says names and states, only with *Siri and Shortcuts may read the
  panes* on. An answer still needs its own switch, the unlocked phone,
  a listed choice and the spoken yes.
- **Grants.** None new.
- **Input across a trust boundary.** A pane's name, from the hub: its
  spoken forms are made from `Speech.plain` of it, hold letters, digits
  and spaces only, two at most, capped in length. What Siri heard: it
  resolves only to listed panes; two panes heard the same are both
  handed back, never one picked.
- **A choice is not read the new way.** "two" is not the choice `2`:
  the answer's matching is untouched, with a test.
- **Logged:** nothing. **Dependencies:** none.

## 5. Privacy check

Names in tests and docs are synthetic (`deploy`, `web-api-2`,
`alice-laptop`). No host, person or secret.

## 6. Test plan

| # | Test | Kind | Expected |
|---|------|------|----------|
| 1 | a hostile name's spoken forms | unit-security | letters, digits, spaces; capped; the same name heard |
| 2 | a choice is not read as a name is | unit-security | "two" does not pick `2` |
| 3 | the switch off | app unit-security | no entity, no name, no synonym to the system |
| 4 | two panes heard the same | unit | both, Siri asks |
| 5 | names with digits, number words, letters against digits | unit | resolve; digits not spelt one by one |
| 6 | the other ways a name is said | unit | as listed; none for a plain word |
| 7 | every suggested pane's synonyms said back | app unit | mean that pane |
| 8 | *Sessions* in the app's Info.plist; phrase count | app unit | present; under 1000; ten shortcuts at most |
| 9 | Siri itself | by hand, the owner | "How are my sessions going" is taken |

No end-to-end case: nothing reaches a hub that did not before.

## 7. Documentation

`docs/features/siri.md`: the sentences, the app's spoken names, a
pane's name, security.

## 8. Implementation steps

1. `Asked.heard`, `Asked.spoken`, `Asked.rows`; their tests.
2. The phrases, the synonyms on `PaneEntity`, *Which pane?*; the name
   in `project.yml`; the app's tests.
3. The feature page and this plan.

---

## Review (after implementation)

- [x] Diff matches the plan. One thing dropped against the issue's
      draft and said in section 2: a session's name as a synonym.
- [x] Security rules (AGENTS.md section 2) hold: no new grant, switch
      or request; the answer's matching is untouched and tested.
- [x] Privacy check passed: `scripts/prepush-check.sh` clean and diff read
- [x] Docs and diagrams updated

**Built on the Mac** (Xcode 27.3, and the 27.3 beta for the poses).
`DisplayRepresentation` takes `synonyms`, `@Parameter` takes
`requestValueDialog`, and the metadata step accepts the phrases. The
first run found one fault: a fourth alternative name, with which the
app is not installed. Fixed in section 2.

Still no machine's to decide: whether Siri takes *sessions* for the
app. That is the owner's hand check, on a TestFlight build.

## Test run

On the owner's Mac, commit `cef3447` (the code is `187a40b`'s), in
four local runs, since the link to the Mac did not last a whole suite:

| Configuration | Run | Result |
|---|---|---|
| Linux | each | 508 tests, none failed, one skipped as before |
| iPhone: UI tests and the app's unit tests, `VoiceTests` among them | `20261225-212936-cef3447` | 60 tests, none failed, 8 skipped |
| Folded Duo | `20261225-212936-cef3447` | 36 tests, 8 skipped, 3 failed: the three against the throwaway hub, after the link and the hub's forward with it had gone |
| Folded Duo, those three, the link up | `20261225-215005-cef3447` | 3 passed |
| Open Duo (27.3 beta) | `20261224-211046-187a40b` | 31 passed, 5 skipped as before |
| Part-folded Duo (27.3 beta) | `20261224-211046-187a40b` | 31 passed, 5 skipped as before |

Secret and privacy checks clean in each. The second run's results were
collected from the Mac after its link dropped; the run went on there
to its end.

**The hosted run did not happen.** In five attempts over two days
GitHub handed `mac / build` no runner ("The job was not acquired by
Runner of type hosted"), so the pull request's `mac` checks are red or
cancelled without a step of them having run. What the Mac's runs do to
a Mac in use, and what a lost link costs, is issue #66.
