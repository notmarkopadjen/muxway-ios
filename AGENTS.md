# AGENTS.md: muxway-ios

Rules for anyone, human or AI agent, working on this repository. Read all of it before changing anything.

This is a client for [muxway](https://github.com/notmarkopadjen/muxway), which lets you reach your tmux sessions from anywhere: the iPhone app, made for iPhone Duo first, and its Apple Watch companion.

## 1. Privacy: nothing personal ever reaches GitHub

This repository is public. Git history is permanent: a value that was
committed once can be recovered from history, forks and mirrors even after it
is deleted. Treat every commit as published.

Never commit, in code, comments, docs, tests, fixtures, screenshots, logs or
commit messages:

- host names, IP addresses, domains, ports or paths of any real machine
- names, e-mail addresses, phone numbers or account names of real people
- the names of private projects, services, companies or employers that use
  this project
- keys, tokens, passwords, certificates, session ids, cookies, TOTP secrets
- real tmux pane content, real shell history, real agent transcripts
- anything of an Apple account: a team id, a bundle id that names a person
  or a company, a device identifier or serial, a provisioning profile, a
  signing certificate, an APNs or App Store Connect key

This includes the author and committer of every commit: commits carry
the repository's configured identity, a GitHub noreply address, never a
personal e-mail address. Do not override it with `-c user.email`,
`--author` or the `GIT_AUTHOR_EMAIL` and `GIT_COMMITTER_EMAIL`
variables; a worktree or clone without an identity is a reason to stop,
not to invent one.

Use placeholders instead: `hub.example.com`, `192.0.2.10` (RFC 5737),
`2001:db8::1`, `alice`/`bob`, `+15555550100`, `<token>`,
`com.example.muxway`, `ABCDE12345` for a team. Test fixtures are
synthetic. Screenshots are taken against the test environment only, in a
simulator.

The Mac that builds and tests this client is the owner's own. Its
account, its host names, its SSH destination and its paths are private
like any other machine's: scripts read the destination from the
environment, a run's logs have the home path replaced before they leave
the run directory, and nothing from them is pasted into an issue, a
pull request or a commit unread.

**Before every push** run the pre-push check (`scripts/prepush-check.sh`,
which needs [gitleaks](https://github.com/gitleaks/gitleaks) installed):
it runs a secret scanner over the outgoing commits and a grep for the
project's deny-list (`.denylist`, not committed, one pattern per line for
the owner's own host names, domains, numbers and names). Then read the full
diff yourself, the commit headers included: a deny-list match on an
author or committer line is a finding. If anything slipped into a commit, do not push: rewrite the
local history first. If it was already pushed, say so at once; rotating the
secret is the fix, deleting the file is not.

## 2. Security is the product

A tmux session is a shell. Whoever can type into a pane controls that
machine, so muxway is a remote shell service and is built like one.

- Every connection is authenticated and encrypted. No plaintext transport
  except to localhost, and no "trusted network" bypass.
- Least privilege: a client token names which hosts and panes it may read
  and which it may write. Read and write are separate grants.
- Panes are opt-in. Nothing is exposed unless the host owner marked it.
- Input is a narrow interface: text, and a fixed whitelist of named keys.
  No raw escape sequences from clients.
- Secrets are never logged, never echoed back, and compared in constant time.
- Rate limits and lockouts on every authentication step.
- Every write to a pane is audit-logged on the host: who, when, which pane,
  how many bytes (not the content).
- Dependencies are few, pinned and reviewed.
- When in doubt, deny. A feature that weakens any of the above needs an
  explicit decision by the owner, written down in the plan.

For this client in particular:

- A token lives in the Keychain, on this device only, never in
  preferences, a file, a log, a widget's timeline, a notification or
  iCloud.
- No signing material ever enters the repository or a workflow's log:
  no certificate, profile, team id or key. Signing is the owner's, with
  the owner's own account: by hand in Xcode, or by the one workflow that
  uploads to TestFlight (`.github/workflows/ci.yml`, after the tests, the owner's
  decision of 2026-12-08), which reads the owner's App Store Connect key,
  team and identifier from the repository's secrets, never runs for a
  fork, keeps no artifact and shows only redacted lines of its build.
- A write that starts outside the app (a notification's action, the
  watch, a widget, a link) is checked again against the last listing
  before anything leaves the phone, and the watch writes only where the
  owner allowed it.

## 3. Open, documented architecture

Third parties are meant to build their own clients. The API is the product's
public face:

- The protocol is specified in `docs/` (in the core repository) before or
  together with the code that implements it, versioned, with examples.
- Every flow is explained with a diagram. Use Mermaid in Markdown (GitHub
  renders it): sequence diagrams for flows, state diagrams for lifecycles,
  class or component diagrams for structure. Use an image only when Mermaid
  cannot express it, and commit its source next to it.
- Every feature has a page in `docs/features/` describing what it does, how
  to use it, and its security considerations.
- Docs are updated in the same commit as the behaviour they describe.

## 4. Look and feel

Retro, and standing where Apple's guidelines put things (the owner's
decision of 2026-12-06, look **D2**, picked from screenshots of a
prototype). The rule:

**The system says where; the app draws what.**

- **Every bar is the app's own, drawn retro.** The section bar (*Panes*,
  *Inbox*, *Mail*, *Set*) and the pane view's actions (back, park,
  switch, keys, more) are square cells in the theme's ink: a glyph, a
  caps label under a section's glyph, the selected cell inverted, a
  count as `[2]`. The system's tab bar and navigation bar are hidden;
  neither can be restyled by public API (tried on iOS 27.2).
- **Where a bar stands is the system's answer, never the app's guess.**
  The app's bars follow the edge the system reports for its own bars
  (`toolbarVerticalEdge`): a column at the trailing side on iPhone Duo's
  outer display and in inner landscape, a row at the bottom elsewhere.
  Layout is by size class and by what the system reports, never by
  device name, pose or orientation. Nothing is drawn in the fold's
  division region or under a camera's occlusion region.
- **What the app-drawn bars owe**, since the system no longer gives it:
  the back gesture from the edge, a VoiceOver label, trait and value on
  every cell (the count is spoken), Dynamic Type and Bold Text, a
  44 pt target, a pressed state, Increase Contrast and Reduce Motion.
  Each has a test. A bar that cannot keep one of these goes back to the
  system's component for that bar alone, and the plan says so.
- **What stays the system's:** sheets, menus, alerts and confirmation
  dialogs, the keyboard, the status bar, the Dynamic Island and the
  home indicator, notifications. Their shape and material are not bent.
- **Themes are the family's three:** amber (the default), green and
  paper, with the colour values of the core's `docs/ui-guideline.md`.
  The theme is a setting, as in the other clients. A waiting pane uses
  the theme's `bright`, never another theme's colour.
- Monospace type everywhere, the pixel font for headings, sharp
  corners, box drawing, no glass in the app's own layer.
- Every pair of text and background colours of a theme meets 4.5:1, and
  a test says so. Text that carries meaning is never smaller than the
  platform's minimum, whatever the font.
- On the watch retro is native as on every small screen: respect the
  device. A complication is drawn by whatever face holds it, in the
  face's tint; meaning is in the glyph and the word, never in a colour
  alone.

The decision, what was tried and what is still unseen are in
`docs/plans/2026-12-06-ios-client.md`, section 2.7.

The clients are one product. The core repository's `docs/ui-guideline.md`
(https://github.com/notmarkopadjen/muxway/blob/main/docs/ui-guideline.md)
says what every client shows (naming, the lens, the pane list, the pane
view with its strip and tiles, the look, and which action each key or
gesture triggers), what is web-only, what is Android-only and what is
iOS-only. A change to a shared feature starts there and is made in every
client that has it, this one included; a gesture is added to its table
before it is bound here.

## 5. How work is done

Every feature follows `docs/templates/feature.md`:

1. **Plan.** Write the plan from the template and present it in the console
   for the owner to review: goal, design, API changes, diagrams, security
   analysis, test plan. No code before the plan is approved.
2. **Implement** the approved plan. Small commits, each building and passing
   tests.
3. **Local review.** Review the full diff against the plan, the security
   rules and the privacy rules above, and fix what is found.
4. **End-to-end tests.** Write and run them (section 6). A feature is not
   done until its end-to-end tests pass and the run is recorded.
5. **Docs.** Feature page, protocol changes and diagrams updated.

Every change goes through a pull request. `main` takes no direct pushes
and merges only after the end-to-end run has passed. A pull request's
CI runs the smoke subset of the UI tests (`scripts/ui-smoke.txt`), not
every test: the feature's own end-to-end and UI tests are run on the
Mac before pushing (`scripts/e2e.sh`, `MUXWAY_TESTS`), and the pull
request names that run. The nightly run runs every test (the owner's
decision of 2026-12-10, `docs/testing.md`, *CI*).

Say what was not run. Code for the app and the watch cannot be compiled
on a machine without Xcode: a change written there is unbuilt until a
macOS run has built it, and its pull request says so in those words.

## 6. Testing

End-to-end tests carry the most weight, and security tests are first among
them. Every feature's test plan has a security section: authentication
missing, wrong or expired; a token used beyond its grants; replay; injection
through pane names, text and keys; oversized and malformed input; rate
limits; and that no secret appears in any response or log.

- End-to-end tests run the real binaries against a throwaway tmux server and
  a test hub, never against a real machine.
- The protocol package is tested with `swift test` on Linux and on macOS
  against a hub built from the core checkout. UI tests are XCUITest on
  simulators (an iPhone, iPhone Duo, an Apple Watch) on the Mac, against
  the throwaway hub on the Linux machine, reached through a loopback
  port the run's own SSH session forwards.
- Every run writes a run directory: `summary.md`, `results.xml`, the log
  of every component, the secret search's result, and for UI tests a
  screenshot at each step and on failure.
- Every run is recorded as a test run: a GitHub issue labelled `test-run`
  (see `docs/testing.md`), with its date, commit, environment, result per
  test, and links to the logs and screenshots.
- **The Mac half runs whenever the Mac answers.** The owner's rule
  (2026-12-07): *"Always run if mac is available, but only warn if
  it's not."* `scripts/e2e.sh` runs the Linux suite, then asks the Mac
  for an answer over SSH, with a timeout of seconds. When it answers,
  the round runs the Mac half there: the packages on macOS, the watch
  app's build, the iPhone, the folded iPhone Duo, and the open and
  part-folded Duo with the Xcode 27.3 beta. When it does not, the round
  warns, says what was skipped, and GitHub's hosted runners carry the
  Mac half. A round whose Mac half fails or never reports is a failed
  round.
- **A full Mac half is asked for when the owner may be at the Mac.**
  The owner's rule (2026-12-25), after two rounds ran on the Mac at
  once while it was in use: a full Mac half boots up to four
  simulators and builds twice, for half an hour or more. An agent that
  cannot tell whether the owner is working there asks before starting
  one, and says what it will do there. The **light** Mac half
  (`MUXWAY_MAC_LIGHT=1`: the build, the app's unit tests and the UI
  tests named in `MUXWAY_TESTS`, one simulator) needs no asking. The
  full one runs unasked when the owner has asked for it or has said
  they are away.
- **One run holds the Mac at a time.** `scripts/mac-run.sh` asks the
  Mac before it copies anything; a round that finds a run there, or
  gets no answer to the question, warns and goes on without the Mac
  half. A Mac half is ended at its deadline (90 minutes, the light one
  20) and when its round is interrupted: its own processes and its own
  simulators, never another's.
- **The Mac is reached over SSH, never through GitHub.** Builds and
  simulator tests are started there by the owner's agent, in a clone
  under the account's `~/sources`, one run at a time. A run installs
  nothing, downloads nothing and changes no setting on the Mac, and
  creates only simulators of its own and deletes them. No self-hosted
  runner is ever registered for this repository: it is public and the
  Mac is personal.
- **A test run never touches a signing identity.** It builds for the
  simulator with the repository's placeholders on every `xcodebuild`
  command line (`com.example.muxway`, team `ABCDE12345`, manual
  signing, signed ad hoc). The Mac's clone holds the owner's own
  `Config/Local.xcconfig` (ignored by git), which the owner uses to
  archive for TestFlight (`docs/features/testflight.md`); the tests
  never use it, and check `s17` fails a run in which any of its values
  appears.
- **Workflows run on GitHub's own runners only.** `ci` runs on every
  pull request and every push to `main`: a Linux job for the packages
  and the end-to-end suite, and the hosted macOS one that builds the
  app for the simulator and runs the simulator tests (added on
  2026-12-07, see the plan's 2.8), as five jobs at once, the free
  plan's macOS limit (the owner's decision of 2026-12-09: free hosted
  runners only): one builds the app once, four run the UI tests in
  shards, one for the iPhone and three for the slower folded Duo, booting while the build runs. A change that touches only
  `docs/**`, `**/*.md` or `LICENSE` runs the Linux job alone. These
  hold no secret. A pull request and a push to `main` run the
  smoke subset of the UI tests (two jobs besides the build); the
  nightly run, at 02:00 UTC on `main`, runs every test in the four
  shards and uploads nothing. The last job, on a hosted macOS runner too, archives
  the app signed and uploads it to TestFlight with the owner's secrets,
  only after every test passed (added on 2026-12-08, see
  `docs/plans/2026-12-08-duo-cover-polish.md` and
  `docs/features/testflight.md`); no other job is given a secret.

## 7. This repository

The iPhone and Apple Watch client for muxway. It speaks only the published
muxway protocol (see the `muxway` repository's `docs/protocol/`), version
1: every request goes to `/v1/...` and nowhere else.

- **Layout.** `Packages/MuxwayProtocol` holds two libraries that import
  Foundation alone and so build and test on Linux: `MuxwayProtocol`
  (every rule that is not a pixel, and the calls to a hub) and
  `MuxwayClient` (the app's one model). `Packages/MuxwayShared` is the
  Keychain vault. `App/` holds the iPhone app, the watch app, its
  widgets and the tests. `docs/ARCHITECTURE.md` is the entry point.
- **The Xcode project is generated** from `project.yml` by XcodeGen
  (`scripts/xcodegen.sh`, pinned by commit, built inside the clone) and
  is never committed. Identifiers in the repository are placeholders;
  the owner's go into `Config/Local.xcconfig`, which is ignored.
- **No third-party code is linked.** Build tools and the bundled font
  are in `THIRD_PARTY.md`.

Building and testing:

- `scripts/swift.sh test` runs the packages' tests: with the machine's
  own Swift on a Mac, in the official container image pinned by digest
  elsewhere.
- `scripts/e2e.sh` is the suite: the hub built from the core checkout
  (`MUXWAY_CORE`, default `../muxway`), the packages' unit, model and
  end-to-end tests in the container and, with `MUXWAY_MAC` set to the
  Mac's SSH destination, the Mac half (`scripts/mac-run.sh`: the app,
  the watch app, XCUITest on simulators, against a throwaway hub
  through a forwarded loopback port). It writes a run directory under
  `test-runs/`. Only one suite runs on a machine at a time, and the
  Mac half holds the Mac alone (`scripts/mac-hold.sh`, the Mac's side:
  a lock, a detached run, its status, its end). `MUXWAY_MAC_LIGHT=1` is
  the light Mac half. `scripts/mac-run-selftest.sh` tests the two
  scripts without a Mac, and is part of the suite.
- `scripts/check-run.py` searches a run directory for the run's
  secrets and for anything of the Mac; `scripts/record-run.sh <run
  directory>` records a run as the GitHub issue section 6 asks for.
- `docs/features/mac.md` is the contract for the Mac: what a run needs
  there and what it never does there.

- `docs/plans/` holds the plans; `docs/templates/feature.md` is the
  template every plan follows.
- `scripts/prepush-check.sh` is the pre-push check of section 1.
