# Testing

End-to-end tests are the main line of defence, and security tests come
first. See AGENTS.md section 6 for the rules; this page describes the
mechanics.

## Where each thing is tested

| What | Where | How |
|---|---|---|
| `MuxwayProtocol`: every rule, `Api`, `Json`, the transport | Linux (the pinned Swift container), and macOS | `swift test`: XCTest, the Android client's cases ported one for one |
| `MuxwayProtocol` against a real hub, agent and tmux | Linux, in the same container | the end-to-end class `E2ETests`, started by `scripts/e2e.sh` with the core's binary |
| `MuxwayClient`: the app's model | Linux and macOS | `swift test` against `FixtureHub`, a synthetic hub behind the same `Transport` |
| The app, the watch app, the widgets | a Mac (the owner's, and GitHub's hosted macOS runner) | `xcodebuild`, unsigned, for the simulator |
| The app's unit tests (the Keychain item, Siri's actions, the widget) | the Mac, an iPhone simulator | XCTest hosted in the app |
| UI tests | GitHub's hosted macOS runner and the owner's Mac, an iPhone 18 Pro and a folded iPhone Duo simulator | XCUITest (`FlowTests`): against the fixture hub everywhere, and on the owner's Mac three tests against the run's throwaway hub through a forwarded loopback port (one pane read and typed into; two real panes in two tiles; a drag on a pane whose program has the mouse, `cat -v` showing the wheel's bytes), in every configuration of the round |
| iPhone Duo open and part-folded | the owner's Mac only (in every round that reaches it), with Xcode 27.3 beta | the same `FlowTests` in the `duo-open` and `duo-half` configurations: the test sets the hinge itself (`XCUIDevice.shared.hinge`) |
| What only a device has | the owner's iPhone Duo and Apple Watch | by hand: see *Not covered by any run* |

## The suites

| Suite | Where | What |
|---|---|---|
| unit | Linux and macOS | `Packages/MuxwayProtocol/Tests/MuxwayProtocolTests`: one class per rule, the Android client's cases ported: `Input`, `HubUrl`, `Setup` and `ConnectQr` (the connect code), `Hubs`, `Keys`, `Json` (hostile answers), `Api` against a server that misbehaves (`TinyServer`: no redirect followed, bodies capped, the token in the header only), `Ansi`, `Lens`, `ClaudeLens`, `Board`, `Inbox`, `Feed`, `MailRows`, `Groups`, `Colours`, `Shares`, `Desk`, `Tiles`, `WindowLayout`, `TileLayout` (the fold), `Follow`, `Beside`, `AddMenu`, `Chords`, `Keyboard`, `Commands`, `WatchGate`, `Wire`, `Theme` (every pair of text and background at 4.5:1), and the rules no screen calls yet (`Names`, `Suggest`, `Complete`, `Files`, `Links`, `Markdown`, `Code`, `Changes`, `Clip`, `Speech`), and `Wheel` (the queue, the count and its fallback, a drag's rows to notches, which panes take the drag) |
| model | Linux and macOS | `MuxwayClientTests`: `ModelTests` (the app's model against `FixtureHub`: listing, opening, typing, tiles, the fit, answers from outside, the token never in the preferences), `RulesTests` (notices, the inbox, choices), `GraceTests` (the background task after the app is left) |
| end-to-end | Linux, in the container | `E2ETests`: the protocol layer against a real hub, agent and tmux; the security tests (`testS…`) first, the features (`testF…`) after, and `testZ99_noSecretInAnyLogOfTheRun` last |
| app unit | the Mac, an iPhone simulator | `VaultTests`: the Keychain item's attributes (this device only, never synchronised) |
| app unit | the Mac, an iPhone simulator | `VoiceTests`: Siri's actions called directly (off until switched on, the unlock policies, every refusal before a voice answer, an answer sent once). `WidgetTests`: the widget's timeline, its link, the saved board without a token, and the widget drawn in every theme and state (`widget-small-*`, `widget-medium-*` among the screenshots). Siri itself and StandBy are not driven by a machine: they are the owner's hand checks |
| UI | the Mac, simulators | `FlowTests`: connect, list, open, type, back, the sections, the inbox and a question's answers, a read-only pane, tiles and zoom, full screen, the compact deck and direct typing, the bars' labels and sizes, the accessibility audit, the largest text size, the safe area, the grace after leaving, iPhone Duo's poses, three tests against the throwaway hub (the wheel among them); a screenshot per step |

## The gate, and the Mac

The owner's rule, decided 2026-12-07:

- **GitHub's hosted runners are the gate on every pull request**: the
  Linux suite (`e2e`) and, on hosted macOS (`mac`), the build, the
  packages' tests, and the smoke subset of the UI tests on iPhone 18
  Pro and on the folded iPhone Duo (the owner's decision of
  2026-12-10; *CI* below). Every UI test runs every night.
- **A feature's own end-to-end tests run before it is pushed**, on the
  Mac, in a local round: `scripts/e2e.sh` with the Mac in reach, or
  `MUXWAY_TESTS=<test>,<test>` to run that feature's UI tests in every
  configuration. The pull request names the round and what it ran; the
  smoke subset in CI is not a stand-in for it.
- **A test round (`scripts/e2e.sh`) always includes the owner's Mac
  when it is reachable**, with iPhone Duo open and part-folded.
- **Light without asking, full when asked** (the owner's rule of
  2026-12-25). A full Mac half is heavy on a Mac somebody is working
  on. `MUXWAY_MAC_LIGHT=1` is the light one: the build, the app's unit
  tests and the UI tests `MUXWAY_TESTS` names, on one simulator, no
  pose. An agent runs that unasked, and asks before a full Mac half
  unless the owner has asked for one or has said they are away.
- **One run holds the Mac at a time.** A round that finds a run there,
  or gets no answer to the question, or finds the Mac's disk nearly
  full, prints a `WARNING` saying which and carries on without the Mac
  half, as it does for a Mac that is not reachable.
- **A Mac that is not reachable fails nothing and asks nobody.** The
  round probes it over SSH with a short timeout; if it is not named,
  does not answer, or has no Xcode with the hinge API, the round prints
  a `WARNING` line naming what was skipped (the Mac suites, the open
  and part-folded Duo), writes the same under *The Mac* in
  `summary.md`, and carries on. The skip alone never changes the exit
  status. The summary always says plainly whether the Mac half and the
  poses ran.

Where the Mac's name comes from: `MUXWAY_MAC` (the SSH destination),
`MUXWAY_MAC_DIR` (the clone) and `MUXWAY_MAC_XCODE_BETA` (the Xcode with
the hinge API, a path on the Mac) are read from the environment, and
where it does not set them from `.env.mac` at the top of the checkout:
lines of `NAME=value`, read and never executed, ignored by git
(`.env.*`). No tracked file names the machine.

## Test environment

Tests never touch a real machine. The end-to-end class starts, per test,
its own tmux server on a private socket and a hub and an agent on
loopback with throwaway keys and tokens, inside the container. The UI
run's hub (`scripts/test-hub.sh`) is the same on this machine's
loopback. Fixtures are synthetic: `alice-laptop`, `build-box`,
`hub.example.com`.

One UI run's hub serves every configuration of the round, one after
another, and a test repeated: what a test leaves on a pane's screen is
there for the next. A test that reads a screen for what it did itself
asks for a screen of its own first. The wheel's pane (`x-wheel`) starts
over on ^C, cleared with its history, under `wheel here` and the next
number; before that the part-folded Duo, the last configuration, found
`wheel here` scrolled away and the open one read the iPhone's
wheeldown as its own (issue #19).

The app's debug switches for a UI test (`-debugRegions`, `-debugFrames`)
add elements a test reads. One that lies where a control does is given
only to the test that reads it: with the drawn box of every list row
(`-debugFrames`) on, XCUITest found no point of a row to tap on the
part-folded Duo. And an element reports its frame as it was laid out,
clipped or not: a check of what is in sight cuts the frames by what
shows them.

## A run

```mermaid
flowchart LR
    subgraph L[the Linux machine]
        E[scripts/e2e.sh] --> B[build the hub from the core checkout]
        B --> PT[swift test in the container: unit, model, end-to-end]
        E --> ST[scripts/mac-run-selftest.sh: the run scripts, with no Mac]
        E --> S[scripts/mac-run.sh: is the Mac free? bundle the commit, start the test hub, forward its port, poll]
        C[scripts/check-run.py: secrets, privacy] --> J[scripts/junit-report.py]
        J --> RD[test-runs/id: summary.md, results.xml, logs, screens]
    end
    subgraph M[the owner's Mac]
        S --> HD[scripts/mac-hold.sh: the lock, the run detached]
        HD --> MT[scripts/mac-tests.sh in the clone]
        MT --> X[xcodegen, swift test, xcodebuild build-for-testing]
        X --> U[XCUITest on simulators it creates and deletes]
        U --> SC[output scrubbed of the home path and the machine's names]
    end
    U -- "http://127.0.0.1:port, forwarded" --> H[throwaway hub, agent, tmux here]
    SC --> C
    RD --> R[scripts/record-run.sh: the test-run issue]
```

`scripts/e2e.sh` needs Go, Docker and Python here, and a checkout of the
core (`MUXWAY_CORE`, default `../muxway`). With a Mac named and
answering it also runs the Mac half, the poses included
(`MUXWAY_DUO_POSES`, default `open,half`); otherwise that half is
skipped with a warning and the summary says, in those words, that the
app was neither built nor run (see *The gate, and the Mac*).
`MUXWAY_UI=0` skips the Mac half on purpose.

Every run writes `test-runs/<timestamp>-<commit>/` (ignored by git):

| File | Content |
|---|---|
| `summary.md` | date, commit, environment, totals, the two checks' results, result per test; a Mac script that ended with a failure, or a Mac half that left no status (its SSH session dropped), is a failed row of its own, so a run whose Mac half wrote no results is never called passed |
| `results.xml` | JUnit XML merged from every suite, for tools |
| `environment.txt` | the core's commit, Swift, the OS; with a Mac half, macOS, Xcode and the simulators |
| `logs/swift-linux.log` | the container's build and test output |
| `logs/<test>/hub.log`, `agent.log`, `relay.log` | one directory per end-to-end test |
| `logs/ui/hub.log`, `agent.log` | the UI run's throwaway hub |
| `mac/logs/` | `xcodegen`, `swift-macos`, `xcodebuild-*` and each simulator's console log of the app |
| `mac/timings.txt` | where the Mac half's time went: one line per step (xcodegen, the packages, the build, each simulator booted, warmed and tested), with the clock and the seconds since the start; the summary shows it |
| `mac/xcuitest.txt` | per configuration: the waits for the app to idle that ran out, the steps done again after XCUITest gave up, and the presses made again for the keyboard (see *What XCUITest itself spent and redid* below) |
| `mac/logs/console-check-<configuration>.txt` | s18, per configuration: how many layout feedback loops ("tried to update multiple times per frame") and background tasks left open ("Background task still not ended") the app's console holds, by kind (see *The app's console* below) |
| `mac/screens/<simulator>/<step>.png` | a screenshot per step of the UI tests |
| `secrets-check.txt` | s14: the run's tokens and keys searched in every file of the run |
| `privacy-check.txt` | s16: the deny-list and Mac home paths searched in every file, and the workflows read for a runner of the owner's |
| `mac/local-config-check.txt` | s17, on the owner's Mac: no value of the clone's `Config/Local.xcconfig` (the owner's identifier, group, team, profile) in any file of the run, searched there before the copy back ([features/mac.md](features/mac.md)) |
| `mac-status.txt` | whether the Mac half ran and whether the poses ran, a `WARNING` line for each that did not; it is the summary's *The Mac* |
| `ui-skipped.txt` | when the Mac half did not run, and why |

## The Mac

How a run reaches the Mac, what it needs there and what it never does
there is in [features/mac.md](features/mac.md): the lock, the detached
run and its deadline, the light run, and what a lost link costs
(nothing but the three tests that need the hub on this side, which are
then skipped by name).

`scripts/mac-run-selftest.sh` tests the scripts that start, watch and
end a Mac half, on any machine: the Mac is a directory, `ssh` and `scp`
are stand-ins that run there, and the Mac's test script is one that
waits. Its cases are in every run's results as `scripts.RunChecks`: a
run that comes back whole, a second run refused, a stale lock, no
answer, a lost link, the deadline ending the run's own processes and
simulators and nobody else's, an interrupt, a full disk, the light
run, and a value that is not plain words refused before it reaches the
Mac's command line.

## Recording runs

Every run on `main`, and each feature's final run, is recorded as a
**test run**: a GitHub issue labelled `test-run`.

- Title: `Run <run id>: <passed|failed> @ <commit>`, labels `test-run`
  and `run:passed` or `run:failed`.
- Body: result, commit, totals, where the logs are, then the run's
  `summary.md`. A summary too long for an issue (a full round with the
  Mac half is over 100 kB, GitHub takes 65536 characters) is posted
  without its rows that are ok or skipped, which are counted per kind
  under the table; every row stays in the run directory.
- A green run is closed at once; a red one stays open until the fix
  lands and links back to it.

`scripts/record-run.sh <run directory>` creates the entry. It is run
only after `scripts/check-run.py` found nothing: a summary made on the
Mac's output is never posted unread. It makes the issue with one
request to the REST API and asks again, up to four times, when GitHub
does not answer: on 2026-12-11 one 502 from GitHub left a run that had
passed unrecorded and its job red (run 48767666565).

## CI

One workflow, `.github/workflows/ci.yml`, for every push to `main`,
every pull request and every night, on GitHub's own runners only. It
calls the two test workflows side by side and uploads to TestFlight
only when both passed.

**Smoke on a pull request, everything at night** (the owner's decision
of 2026-12-10, so that a pull request is quick and depends on no
machine of the owner's):

| Run | Linux (`e2e`) | Mac UI tests | TestFlight |
|---|---|---|---|
| a pull request | all | the smoke subset, iPhone and folded Duo | from a branch of this repository |
| a push to `main` | all | the smoke subset | yes |
| every night, 02:00 UTC, on `main` | all | every test, four shards | no |
| by hand | all | every test (or the smoke subset, `smoke`) | yes |

The smoke subset is `scripts/ui-smoke.txt` (connecting, the list, a pane
read and typed into, the bars, the form's two refusals) with the app's
unit tests: `MUXWAY_SMOKE=1` in `scripts/mac-tests.sh`, which fails the
run when the list names a test `FlowTests` does not have. The build and
the packages' tests on macOS run in full every time. A feature's own UI
tests are run on the Mac before its pull request is pushed (*The gate*
above); a test that fails at night is fixed in a pull request of its
own. GitHub e-mails the owner when the nightly run fails, and its
Linux half is recorded as a test-run issue like a push's.

```mermaid
flowchart LR
    C[changes: code or documents alone?] --> E[e2e.yml: Linux]
    C -->|code| M[mac.yml: macOS, iphone and duo]
    E --> T[testflight upload: signed, the owner's secrets]
    M --> T
```

The test workflows hold no secret and name no runner of the owner's; the
upload is the only job with secrets (see below). Every step has its own
time limit.

- **`.github/workflows/e2e.yml`** (Linux) runs `scripts/e2e.sh`: the
  packages' unit, model and end-to-end tests in the pinned Swift
  container, against a hub built from the core. Each run gets a check
  with a per-test table, keeps its run directory as an artifact for 90
  days, and on `main` is recorded as a test-run issue.
- **`.github/workflows/mac.yml`** (macOS, the `xcode-27` image, Xcode
  27.2 selected explicitly) runs `scripts/mac-tests.sh`, the same script
  the owner's Mac runs: XcodeGen from its pinned source (cached, keyed
  on the pin), the app, the watch app and the widgets built unsigned
  for the simulator, the packages' tests on macOS, and the UI tests on
  an iPhone and a folded iPhone Duo simulator the run creates and
  deletes. Since 2026-12-09 it is five jobs at once, the most GitHub
  runs of an account's macOS jobs on the free, Pro and Team plans
  ("Actions limits": 5 concurrent macOS jobs), on free hosted runners
  only (the owner's decision): `build` builds the app and the watch app
  once (`build-for-testing`, incremental from the build of an earlier
  run: `build/DerivedData` cached, keyed on the image, the Xcode and the
  sources, each file given its last commit's time by
  `scripts/restore-mtimes.py`; a build over an earlier build's products
  that fails on a name not found, a package's module built anew and its
  users compiled against the old one, is done once more from nothing
  and the summary's environment says so), hands the products to the shards as an
  artifact, then runs the packages' tests on macOS; at night and by
  hand, four shards,
  `mac (iphone 1/1)`, `mac (duo 1/3)`, `mac (duo 2/3)` and
  `mac (duo 3/3)` (the Duo is the slower simulator, split three ways
  since 2026-12-09, at the owner's ask: the longest job about 27 minutes
  instead of 38), each boot their simulator while the build runs
  (`MUXWAY_ONLY=boot`), take the products as soon as they are uploaded
  (`MUXWAY_PREBUILT=1`) and run their share of the UI tests
  (`MUXWAY_SHARD=k/n`: `scripts/ui-shards.py` deals the tests longest
  first by `scripts/ui-durations.txt`, so every test is in exactly one
  shard; the app's unit tests go with the iPhone's first); on a pull
  request and a push to `main`, two, `mac (iphone smoke)` and
  `mac (duo smoke)`, the same way with the smoke subset. A sixth
  job would wait for a machine with no say in which, and could hold
  back the build the shards wait for. In each job
  `scripts/check-run.py` searches the run directory, and only a clean
  one is kept as an artifact (`mac-run-<run>-build`,
  `mac-run-<run>-iphone-1`, `-duo-1` … `-duo-3`: results, logs, screenshots) for
  30 days; the `mac summary` job merges them (`scripts/merge-shards.py`)
  into one run, `mac-run-<run>`, whose summary has every configuration
  in one table and each job's `timings.txt`. A newer push cancels a run
  it supersedes (a push never cancels the nightly run, nor the night a
  push's); the jobs of one run never cancel each other.

**Running a failed job again.** The products are kept for a day under
the name of the attempt that built them (`products-<run>-<attempt>`).
*Re-run failed jobs* (`gh run rerun <run> --failed`) builds nothing
when the build had passed, so a shard asks for its own attempt's
products first, then for each earlier attempt's, newest first: the
same commit, the same build. After a day they are gone and the shard
says so at once; then only *Re-run all jobs* (`gh run rerun <run>`)
builds them again. Before 2026-12-11 a shard asked for its own
attempt's alone and waited its 35 minutes for products nobody was
building.

**A build no machine took.** GitHub sometimes gives the build job no
machine: the job is cancelled after 15 minutes with *The job was not
acquired by Runner of type hosted even after multiple attempts*, it
has no step and no log, and every shard ends with *the build job ended
without products: completed cancelled* (the first nightly run,
2026-12-10, run 48589960440). No test ran and nothing of the app is
at fault; running the failed jobs again runs the build with them.

**A change to documents alone skips `mac` and the upload**: `ci`'s
first job, *what changed*, compares the pull request with its base (a
push with the commit before it) and calls `mac` only when something
other than `docs/`, Markdown or the licence changed; nothing it builds
or runs reads them, and nothing new would reach TestFlight. `e2e` runs on
every change (it takes three minutes). The skipped jobs report as
skipped, so a required check never waits for one that does not come.

The hosted simulators are several times slower than a Mac on a desk.
The job boots each one twice and launches the app once before the
tests (`MUXWAY_WARM=1`), the tests' waits are 40 s, and the tests
resolve an element from one snapshot of the app's tree, never with
`firstMatch`: a first-match query asks the app's main thread about one
element and one attribute at a time, and on the hosted runner such
walks timed out ("Timed out while evaluating UI query").

As one job the two simulators took 52 minutes (2026-12-07, at
`97e08c9`): XcodeGen from source 3 when its cache missed, the packages'
tests and the build 3, the iPhone's two boots and warm-up 11 and its
tests 9, the Duo's 15 and 8.5. As two jobs that is about 26 and 29
minutes side by side. On 2026-12-09 (run 48269947534, read from the
run's `timings.txt`) the iPhone's step took 36 minutes: the packages
and the builds 4.5, the two boots and the warm-up 10.5, the UI tests
19.5, as the suite has grown; one run before ran into the step's 40,
and with the Duo's job waiting for it (`max-parallel: 1`) a round took
about 70 minutes. Sharded, a shard's boots overlap the build, and its
tests are half a simulator's: a shard's job has 50 minutes, its test
step 40, the build job 40. The warm-up is as long as it was. A step that runs into its limit
leaves no artifact: the run directory is scrubbed of the runner's paths
only when the script ends, and an unscrubbed one is not kept.

**The simulator's system log.** The hosted job sets `MUXWAY_SYSLOG=1`:
`scripts/mac-tests.sh` then keeps, per simulator, what SpringBoard,
runningboardd, testmanagerd, backboardd and launchd said about the app
or about ending a process while the tests ran
(`logs/system-<simulator>.log`, the last 60000 lines, home paths
replaced). It is for the failures that happen where the runner ends or
starts the app between two tests, which the app's own log cannot
explain. It is kept only in a run without a hub: the system logs an
app's launch arguments, the run's token is one of them, and the run's
secret check found it there when this was tried on the owner's Mac. A
round there has a hub and keeps no system log.

**The app's console.** Each configuration keeps the app's own console
from the moment its tests began (`logs/console-<configuration>.log`,
the iPhone, the folded Duo and the two poses alike) and counts in it the two
faults the owner's first run on a device showed in Xcode's console on
2026-12-08: SwiftUI's "onChange(of: …) action tried to update multiple
times per frame", a layout feedback loop, and UIKit's "Background task
still not ended after expiration handlers were called", which comes
before iOS ends the app, together with the warning before it, that the
app's own task `muxway.follow` "was created over 30 seconds ago".
Either one, or a console that was not captured, fails the configuration's check
`s18_noLayoutLoopOrOpenBackgroundTaskInTheConsole_<configuration>`
(`mac.RunChecks`, a result like any test, on the hosted runner too);
`logs/console-check-<configuration>.txt` has the counts, the loops by
the type each was watching. "WCSession counterpart app not installed"
is in the console of every simulator run and is expected: no watch is
paired with the simulator.

**What XCUITest itself spent and redid.** Each configuration's line in
`xcuitest.txt`, which the summary shows, counts three things that fail no
test and that stay in sight. The waits for the app to idle that ran
out ("App animations complete notification not received", 60 s each;
issue #6). And the steps done again after XCUITest gave up on
starting, bringing back or ending an app (issue #5): on the hosted Duo
of run 48092289533 SpringBoard had the app in front half a second after
`activate()`, testmanagerd never passed that on, and XCUITest failed
after 72 s with "Failed to activate … (current state: Running
Background)". `FlowTests` sets such a failure of the runner aside once
(`Failed to launch`, `Failed to activate`, `Failed to terminate`, and
nothing else), does the step again with a fresh `XCUIApplication`, and
writes `retry-<test>.txt` beside the screenshots; a second failure
fails the test as before.
And the presses made again for the keyboard: on the hosted iPhone of
run 48652691732 `testConnectingByTheForm` pressed the form's first
field 0.8 s after it appeared, the field never took the keyboard, and
`typeText` failed with "Neither element nor any descendant has keyboard
focus". A test that types presses through `focus`, which waits for the
element to have the keyboard, presses once more when it does not come
within 6 s, and writes `refocus-<test>-<element>.txt` beside the
screenshots; a second press that is lost fails the test at `typeText`
as before.

**What the macOS job does not do.** The two UI tests that work on
real panes need a throwaway hub, an agent and tmux; the hosted image has
no tmux and the job installs nothing unpinned, so they are skipped
there. The hub is covered end to end by the Linux job, and those UI
tests by a round on the owner's Mac (`scripts/mac-run.sh`, through a forwarded
loopback port). It cannot set iPhone Duo's hinge (Xcode 27.2), so the
open and part-folded Duo never run there. Nothing is signed in the two
test workflows.

The upload, `ci`'s last job, runs after `e2e` and `mac` passed, never for
a fork's pull request: what it does and what it holds is in
[features/testflight.md](features/testflight.md).

## iPhone Duo's poses

Open and part-folded run only where a UI test can set the hinge:
`XCUIDevice.shared.hinge?.angle` (radians), which needs the Xcode 27.3
beta SDK and an iOS 27.3 simulator runtime. Proven on the owner's Mac
on 2026-12-07. Xcode 27.2 does not have it, so GitHub's `xcode-27`
image cannot run them: they are never part of the pull request's gate.

A round asks the Mac for both (`MUXWAY_DUO_POSES=open,half` is
`scripts/e2e.sh`'s default; `scripts/mac-tests.sh` runs them as the
`duo-open` and `duo-half` configurations with the Xcode at
`MUXWAY_XCODE_BETA`). Where that Xcode or the runtime is missing they
are skipped with a warning and the reason. What the pose runs found,
and what is still open, is in [features/duo.md](features/duo.md).

`MUXWAY_TESTS=<name>,<name>` runs only those tests of `FlowTests`, in
every configuration the run has; `MUXWAY_ONLY=open` only the two poses;
`MUXWAY_CONFIGS=<name>,<name>` names what else the run does (`package`,
`watch`, `iphone`, `duo`; all four when unset).

A round on the owner's Mac is the packages, iPhone 18 Pro, the folded
Duo, `duo-open` and `duo-half`. The iPhone and the folded Duo on the
iOS 27.3 runtime as well (`iphone-27-3`, `duo-27-3`) showed no
difference from 27.2 in two rounds and are no longer part of it;
`MUXWAY_COMPARE=1` asks for them.

**Where a UI test's time goes.** The slowest hosted tests were not
waiting for anything that never came, and had no fixed sleep: the time
was XCUITest's own work on a slow machine. `XCUIElement.tap()` looks
the element up, searches the system for anything in its way and then
presses; for one list row in one hosted run those took 11, 31 and 22 s
(`testOpeningAPaneTypingAndGoingBack`, 161 s on the iPhone there and
28 s on the Duo beside it, so much of it is the runner's moment). A
press by the element's coordinate was tried and is not used: it does
the same lookup and search and three lookups more, and on the owner's
Mac it made each of the four slowest tests 1 to 4 s slower. What the
tests themselves spent was one second in every wait for an element
that was already there (`waitForExistence` looks for the first time a
second after it is called): `wait(_:)` now asks once before it waits.
The package's `testADeadServerIsOffline` took 40 s there (8 s on the
owner's Mac, 0.007 s on Linux): Apple's URLSession does not give a
refused loopback connection up at once, and the wait ended with the
request's own 40 s limit. The test's request now has 3 s; the answer
it checks is the same.

**A trap on a long-lived clone.** Stale static products of
`MuxwayProtocol` and `MuxwayShared` in `build/DerivedData` made the app
compile against a frozen interface of the packages (seen on the
owner's Mac on 2026-12-07). When a package's API changed and the app
does not see it, remove `build/` in the clone. A fresh clone, and so
every hosted run, is unaffected.

## Not covered by the gate, or by any run

Listed so nobody takes a green run for them: iPhone Duo's unfolded and
part-folded poses (not in the pull request's gate: they run only in a
round that reaches the owner's Mac: see
[features/duo.md](features/duo.md)), the tiles' own divider on an
active fold on a screen (no pose puts one inside the tiles' view),
one-handed reach on the outer
display, Split View beside another app, the Local Network prompt, a
notification on a Lock Screen and on the wrist, the background
refresh's timing, a paired real watch, double tap, a complication on a
real face, the Smart Stack, the camera's scanner, a real device,
signing, and VoiceOver by ear.

## The suite's contract

Each muxway repository provides `scripts/e2e.sh`. It builds the
throwaway test environment, runs the suite, writes one run directory
under `test-runs/` with at least `summary.md` and `results.xml`
(JUnit), and exits non-zero if any test failed. This one adds the
secret and privacy checks of every file of the run, and a Mac half that
is skipped with a warning, never silently.

Considered and not used: a self-hosted runner on the owner's Mac (the
repository is public and the Mac is personal: AGENTS.md section 6; one
ran the owner's own runs from 2026-12-09 to 2026-12-10, and was removed
at the owner's ask so that no pull request waits on the Mac), an
Allure report on GitHub Pages, and committing runs to the repository
(logs and screenshots would risk leaking private data into permanent
history).
