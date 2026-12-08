# Feature: the folded Duo, the pane down to the bottom, direct typing, TestFlight from the pipeline

> The owner's notes of 2026-12-08, after the first days with the app on
> a real iPhone Duo, asked to be done at once in one pull request. The
> notes themselves are the approval of the design below; this plan writes
> them down, with the security decision they hold (section 4).

## 1. Goal

The owner uses the folded Duo's outer display alone. There the pane
should have the screen, the keyboard should come and go easily, and the
bar should read as icons. Opened, the app should not show the system's
sidebar button. Every pull request should land in TestFlight.

The notes, one by one:

1. The strip's tabs show no state: add the lens's glyph to each tab.
2. *Open beside* in compact width showed a second tile for a moment and
   then it went: not offered in compact width.
3. The deck (line, commands, keys) took much of the outer display: put
   away by default in compact width, brought by a cell of the side bar;
   the pane runs to the bottom.
4. A tap on the pane's cursor raises the keyboard and types straight
   into the pane.
5. The line stays, in the deck, for pasting and sending files. File
   upload was not built: build *Send a file* and an image pasted.
6. The keys are too narrow (the arrows): every key at least as wide as
   `^C` was.
7. The bar's cells are characters: draw them as retro icons. No `K`;
   *add a pane* and *give the size back* are not for the outer display.
8. Opened from the outer display, a round button stands at the top left
   on a row of its own (the split view's sidebar toggle): remove it.
9. The keyboard could not be put away: a tap outside the line, and a
   swipe down anywhere, put it away.
10. The README and the other documents do not match the Android
    client's in content and depth: bring them level.
11. This version to TestFlight automatically from the pipeline, the
    secrets as the repository's secrets.

Out of scope: a share extension, the file sheet, suggestions while
typing directly, the full keyboard board.

## 2. Design

- **Strip** (`PaneStrip`): `[n ◌ name]`, `Lens.glyph` of the pane's state.
- **Pane menu** (`PaneMenu`): *Open beside* and *Beside x* only while
  `model.regularWidth`.
- **Deck** (`PaneScreen`): `deckOut`, false at first; the deck is in the
  bottom inset when `h == .regular || deckOut`. In compact width the
  keyboard cell (*Input and keys*, a toggle) flips it; in regular width
  it toggles the key rows (*Keys*) as `K` did. *Add a pane* and *give
  the size back* only in regular width.
- **Direct typing**: `DirectTyping`, a `UIKeyInput` view with no field,
  in the pane view's background, first responder while
  `ChromeState.direct`. A tap on the tile body whose screen row is the
  cursor's (±1) sets it; any other tap resigns the keyboard. Presses go
  to `AppModel.direct(_:_:)`, which checks each and queues them (one
  request per pane at a time in `send`, so presses would otherwise be
  dropped); `send`'s end flushes the queue: a key alone, or the text at
  the head together. The tiles do not measure while the keyboard is up
  either way.
- **The keyboard goes**: `SoftKeyboard.dismiss()` (resign the first
  responder) on a tap off the cursor's row; a `UISwipeGestureRecognizer`
  (down, simultaneous, not cancelling touches) on the window;
  `scrollDismissesKeyboard` on a pane's rows (interactively) and the list.
- **Files**: `AppModel.sendFile` (size checked, the type from the mime
  or the extension, `Api.sendFile`, the path onto the line), the deck's
  menu (*Send a file* via `fileImporter`; *Paste* sends an image alone as
  a PNG), `fileGoing` shown above the line. The fixture hub takes
  `POST …/files`.
- **Keys**: `BracketButtonStyle(minWidth: 30, minHeight: 38)` and 13 pt.
- **Icons**: `PixelIcon`, nine-by-nine bitmaps on the pixel face's grid,
  drawn by `PixelIconView` in the cell's foreground style; `BarAction`
  and `SectionCell` carry one.
- **Sidebar button**: `.toolbar(removing: .sidebarToggle)` on both
  columns, the detail column's navigation bar hidden where it is made.
- **TestFlight**: `.github/workflows/ci.yml`, after the tests and
  `scripts/testflight.sh` (docs/features/testflight.md).

```mermaid
stateDiagram-v2
    [*] --> Away: compact width, a pane opened
    Away --> Out: keyboard cell
    Out --> Away: keyboard cell
    Away --> Direct: tap on the cursor's row
    Out --> Line: tap on the line
    Direct --> Away: swipe down, tap elsewhere
    Line --> Out: swipe down, tap on the pane
    Direct --> Line: keyboard cell, then the line
```

## 3. Protocol and API changes

None. Direct typing uses `POST /v1/panes/{address}/input` with `text` or
`key` as the line does; files use `POST /v1/panes/{address}/files`, in
the protocol since version 1 and already in `Api`.

## 4. Security analysis

- **Direct typing** adds no new input: each press is `text` (cleaned of
  control characters, capped) or a key of the grammar (Escape and the
  arrows as names, never sequences), checked in the model before the
  queue, and by the hub again. A read-only pane queues nothing; focus
  moving to one ends direct typing. The queue is capped at 256, and a
  refused send drops the rest so that no later press lands where it was
  not meant to. The keyboard has correction and prediction off.
- **Files**: write grant; only the extension of the phone's name leaves;
  8 MiB checked before reading and before sending; the path the hub
  answers is cleaned and only typed when the owner sends the line.
- **TestFlight, the owner's decision of 2026-12-08**: AGENTS.md said no
  workflow holds a secret and no signing material enters a workflow. The
  owner asked for every pull request to reach TestFlight from the
  pipeline, with the secrets as repository secrets. That is a weakening,
  made explicitly by the owner and written down here and in AGENTS.md
  §2 and §6. What bounds it:
  - one workflow alone holds secrets; the test workflows still hold none;
  - it never runs for a fork (`if` on the head repository; GitHub gives
    a fork no secret anyway); `pull_request_target` is never used;
  - the checkout keeps no token; `permissions: contents: read`;
  - no artifact is kept (the archive names the owner's identifiers);
  - the key goes to a private temporary directory, the optional
    certificate to a keychain of the run's own, both deleted with
    `Config/Local.xcconfig` on any exit;
  - xcodebuild's output is never printed whole: on a failure its last
    lines, the team, identifier and key ids replaced; GitHub masks the
    secrets as well;
  - the upload is for internal testing only;
  - the risk left: whoever can push a branch to this repository can run
    code with the secrets. Today that is the owner alone. If the
    repository ever takes collaborators, move the secrets into an
    environment with required reviewers.
- No new dependency.

- **The upload waits for the tests** (the owner, the same day, on seeing
  a build uploaded while the Mac's tests still ran): `ci.yml` calls
  `e2e.yml` and `mac.yml` and uploads only when both passed. The test
  workflows are called without secrets.

## 5. Privacy check

The fixture's path (`~/.muxway/inbox/20261208-120000-fixture.png`) is
made up. The owner's screenshot that showed the sidebar button held real
pane names and was not committed, quoted or described beyond the
button. The workflow and the docs name the secrets, never their values.

## 6. Test plan

| # | Test | Kind | Expected |
|---|------|------|----------|
| 1 | `testDirectTypingSendsNoControlCharacterAndNoKeyOutsideTheGrammar` | unit (model), security | escape, BEL, a raw sequence and `Enter; rm` refused, nothing sent |
| 2 | `testDirectTypingIntoAReadOnlyPaneSendsNothing` | unit (model), security | nothing queued or sent |
| 3 | `testDirectTypingKeepsAtMostTheCapWaiting` | unit (model), security | the 257th press refused |
| 4 | `testAFileTooLargeEmptyOrForAReadOnlyPaneNeverLeaves` | unit (model), security | no request, the line untouched |
| 5 | `testDirectTypingSendsEveryPressInOrder` | unit (model) | `echo hi` then Enter arrive in order, in fewer requests than presses |
| 6 | `testAFileGoesToTheInboxAndItsPathOntoTheLine` | unit (model) | the path at the line's end |
| 7 | `testCompactWidthPutsTheDeckAwayUntilTheKeyboardCellBringsIt` | UI | no line at first, the body to the bottom, the cell brings and takes the deck, an arrow key ≥ 44 pt and as wide as `^C`; shots `compact-deck-away`, `compact-deck-out` |
| 8 | `testATapOnTheCursorRowTypesStraightIntoThePane` | UI | `▮ DIRECT`, a keyboard, `ls -la` in the pane; a swipe down ends both; shot `direct-typing` |
| 9 | `testATapOnThePaneOutsideTheLinePutsTheKeyboardAway` | UI | the keyboard goes, no direct typing |
| 10 | `testOpenBesideIsOfferedOnlyWhereTwoTilesFit` | UI | *Open beside* in regular width only; shot `pane-menu` |
| 11 | The existing UI tests, the deck brought first in compact width (`openDeck`) | UI | as before |
| 12 | `testEveryBarCellIsLabelledAndLargeEnough` with the keyboard cell's new name | UI | every cell labelled, 44 pt |

## 7. Documentation

`docs/features/pane-view.md` (the strip, the deck, direct typing, the
keyboard going, security), `look.md` (the icons, compact width's cells),
`duo.md`, `attachments.md` (built now), `testflight.md` (the pipeline),
`docs/testing.md`, AGENTS.md §2 and §6; README and the feature pages
brought level with the Android client's.

## 8. Implementation steps

1. The model: direct typing's queue, `sendFile`, the fixture's files; tests.
2. The pixel icons and the bars.
3. The pane view: the deck, the strip, the menu, direct typing, the
   keyboard going, the keys, the sidebar button.
4. The UI tests.
5. TestFlight: the script and the workflow.
6. The documents.

---

## Review (after implementation)

- [x] Diff matches the plan
- [x] Security rules (AGENTS.md section 2) hold, with the TestFlight
      exception written down above and in AGENTS.md
- [ ] Privacy check passed: `scripts/prepush-check.sh` clean and diff read
- [x] Docs and diagrams updated

Found on the way (the owner's folded Duo, build 3): the bars could fall back to rows
on the outer display and stay so. Each screen's probe was keyed by the screen's name, so
an old copy of a screen going took away the report of the copy that replaced it. Each
probe is now keyed by its own copy (`ChromeTests`).

## Test run

The packages' tests ran on Linux in the pinned container (all pass, the
new model tests included). **The app, the watch app and the UI tests are
unbuilt**: this change was written on a machine without Xcode, and is
unbuilt until a macOS run (the hosted `mac` job, or a round on the
owner's Mac) has built it. The TestFlight workflow has not run.
