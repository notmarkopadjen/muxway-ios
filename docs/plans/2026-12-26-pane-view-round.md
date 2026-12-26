# Feature: the pane view's round of 2026-12-24: bars, a shell after Claude, photos, the microphone

> The owner's go-ahead of 2026-12-26 (*"build all in one PR to save
> time"*) on issues #58, #59, #60, #61 and #62, which is this plan's
> approval. Each issue holds its own proposal and open decisions; where
> the owner had not answered one, the issue's recommended answer is
> taken and listed in section 2, for the owner to overrule in review.

## 1. Goal

Five things the owner said of the pane view on iPhone Duo on
2026-12-24, in one pull request:

- #60: *"the main tab showing panes, inbox, mail, and settings is
  always visible, and it occupies a lot of space … would like to see
  those only when I'm on a pane list menu."*
- #62: the bar's third cell, *next pane*: *"I don't need that. I can
  just swipe."*
- #58: *"when I exit Claude, it still shows me the most recent and
  helper commands over the text box for Claude, even though I'm in a
  console."*
- #59: *"it only allows me to pick a file. If I want to upload an image
  from a gallery, like a screenshot, I cannot do that."*
- #61: *"I don't see the voice input that I have on other clients."*

Out of scope: the bar's cells in the status row (withdrawn by the
owner, #62); a raised file cap for videos (the core's); several photos
at once; a microphone with the deck away; the web's half of the shell
rule (muxway#518).

## 2. Design

**The section bar (#60).** `AppModel.sectionBarShown(regular:)`: shown
unless the section is *Panes*, a pane is open, and the pane view has
the screen (compact width: the view is open; regular width: full
screen). `BarsRoot` leaves out the bottom row, or the lower part of the
side column, when it says no. Decisions as recommended: with the list
beside the pane the bar is shown; no new count while it is away; a
section's own pages keep it.

```mermaid
stateDiagram-v2
    [*] --> List: Panes, Inbox, Mail, Settings
    List --> PaneView: a pane opened (compact), or full screen (regular)
    PaneView --> List: back, or the edge swipe
    note right of List: section bar shown
    note right of PaneView: section bar away
```

**The next pane (#62).** The cell leaves the bar. `BarAction.menuOnly`
marks an action that is never a cell: the pane view's cells end at the
keyboard cell, and everything after it, *Next pane* and *Previous
pane* first, is a row of the three dots' menu. The swipe and the two
chords are unchanged.

**A shell after Claude (#58).** `Lens.agent` answers none where
`Commands.isShell(command)`: the title is not asked. Reproduced on a
throwaway tmux server first: a child that writes a spark title and
exits leaves `bash` as the pane's command and the spark in its title,
so the listing is right and the rule was the fault.

**Photos (#59).** A second row in the line's menu, *Send a photo or
video*: `PhotosPicker`, one image or video, the compatible encoding (a
JPEG for a HEIC photo). The item arrives as a file of the system's
(`PickedMedia`, a `FileRepresentation`): its size is read, then its
bytes when they fit, then `AppModel.sendFile` as for any file. Over the
cap: `Files.tooLarge`, the size said. Decisions as recommended: two
rows, JPEG asked for, videos offered and refused over the cap, one
item, the menu and not a cell in the deck (the microphone took the
room).

**The microphone (#61).** `Recorder` (the app): `AVAudioEngine`'s
input, resampled to 16 kHz mono 16-bit on the audio thread, gathered in
`Clip` on the main actor, sixty seconds at most; the session active
only while it records. `AppModel.hear` (the package): the WAV to
`Api.transcribe`, the words onto the line. The deck shows `◉` where
`AppModel.hears`; one press down starts a clip, and how long the press
lasted says whether lifting ends it. Decisions as recommended: in the
deck only, not while typing directly, the watch unchanged. The
sequence diagram is in `docs/features/pane-view.md`, *The microphone*.

## 3. API changes

None. `GET` and `POST /v1/transcribe` and `POST
/v1/panes/{address}/files` are used as the protocol has them.

## 4. Security analysis

- **Nothing new is exposed and no grant is widened.** The section bar
  and the menu rows are layout. The shell rule shows less, never more.
- **Photos:** no photo library permission (the picker is another
  process); a writer's call, checked in the model and by the hub; the
  size checked before the bytes are read and again before they leave;
  only the type's extension travels; nothing is kept on the phone. What
  is inside a photo (place, time, camera) travels with it to the
  owner's own host: said in the feature page, not stripped.
- **The microphone:** the system's permission at the first clip; the
  session closed the moment a clip ends; the clip in memory only, to
  the owner's hub only, never logged; dropped when the focus, the deck
  or the app leaves. The heard text is cleaned, shown on the line and
  typed only when the owner sends it. A read-only pane and a hub
  without a transcriber have no button, and the model refuses again;
  one clip every five seconds here and at the hub.
- **Debug switches:** `-uitestClip` and `-uitestPhoto` are read in a
  debug build alone (`Stubs`), as the fixture hub is.
- No decision here weakens a rule of AGENTS.md section 2.

## 5. Test plan

- Package (Linux): `LensTests`, `CommandsTests` (a shell with a spark
  title; a version number with one), `ModelTests` (the section bar's
  rule in both widths; a pane whose command changes between two
  listings; a clip heard, too short, too soon, refused by the hub, no
  microphone for a read-only pane or without a transcriber, the hub
  asked once; a file over the cap).
- Flow tests (the Mac's simulators): the section bar away and back; no
  next-pane cell, the menu's two rows move the focus; a shell Claude
  has left has the shell's row; a clip dropped, a clip heard onto the
  line and not sent; no microphone on a read-only pane; a photo's path
  onto the line. The older tests that looked for a section's cell in
  the pane view now look where it is.
- Security: the refusals above are each a test that nothing left
  (`hub.seen`, `hub.clips`); the run's secret and privacy checks.

## 6. Docs

`look.md` (the bars), `pane-view.md` (the deck, the gestures, *The
microphone*), `lenses.md`, `attachments.md`, the README. The core's
`docs/ui-guideline.md` rows for iOS (the section bar, a file, speak,
the shell rule) change in the core repository.

## 7. Review and test runs

Read against the plan, the security rules and the privacy rules; what
the review changed: the flow test for the menu pressed the view's
hidden chord button of the same name, and now presses the menu's own
row. `testTheSectionBarIsAwayWhileThePaneViewHasTheScreen` joins the
smoke list, since every pull request's bars depend on it.

| Run | What | Result |
|---|---|---|
| `20261226-100742-0d609d8` | Linux suite; the Mac's light half (build, the app's 24 unit tests, 11 UI tests on the iPhone simulator) | Linux passed; 10 UI tests passed, the menu test failed on its own query |
| `20261226-103333-f308b91` | Linux suite; the light half with 19 UI tests: the seven new ones and every older one that reads the bars | passed: 574 tests, 0 failed, 1 skipped (as before) |
| `20261226-104511-8b5b1c2` | The whole suite, at the owner's word: Linux; on the Mac the package, the watch, the iPhone, the folded Duo, the open and the part-folded Duo | every UI test passed (iPhone 34, folded Duo 34, open 37, part-folded 37; the rest skipped where they do not apply); one package test failed on macOS: a hub was asked for its transcriber twice, by two listings at once |
| `20261226-114801-2ad56be` | After the fix (`Conn.probed` set before the first answer): Linux, and the package's tests on macOS | passed: 1046 tests, 0 failed |

A throwaway tmux server, by hand: a child that sets the title to a
spark and exits leaves `bash` as the command and the spark in the
title (issue #58, step 1).

The app's own code is the same in the last two runs but for that one
line of the model, so the simulators were not run a second time.

**Not verifiable by the
suite:** a real microphone, the hold with a finger, a real pick from
the photo library and a HEIC photo arriving as a JPEG.
