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
| The app's unit tests (the Keychain item) | the Mac, an iPhone simulator | XCTest hosted in the app |
| UI tests | GitHub's hosted macOS runner and the owner's Mac, an iPhone 18 Pro and a folded iPhone Duo simulator | XCUITest (`FlowTests`): against the fixture hub everywhere, and on the owner's Mac two tests against the run's throwaway hub through a forwarded loopback port (one pane read and typed into; two real panes in two tiles), in every configuration of the round |
| iPhone Duo open and part-folded | the owner's Mac only (in every round that reaches it), with Xcode 27.3 beta | the same `FlowTests` in the `duo-open` and `duo-half` configurations: the test sets the hinge itself (`XCUIDevice.shared.hinge`) |
| What only a device has | the owner's iPhone Duo and Apple Watch | by hand: see *Not covered by any run* |

## The gate, and the Mac

The owner's rule, decided 2026-12-07:

- **GitHub's hosted runners are the gate on every pull request**: the
  Linux suite (`e2e`) and, on hosted macOS (`mac`), the build, the
  packages' tests, and the UI tests on iPhone 18 Pro and on the folded
  iPhone Duo.
- **A test round (`scripts/e2e.sh`) always includes the owner's Mac
  when it is reachable**, with iPhone Duo open and part-folded. No
  approval is asked per run.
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

## A run

```mermaid
flowchart LR
    subgraph L[the Linux machine]
        E[scripts/e2e.sh] --> B[build the hub from the core checkout]
        B --> PT[swift test in the container: unit, model, end-to-end]
        E --> S[scripts/mac-run.sh: bundle the commit, start the test hub, ssh -R port]
        C[scripts/check-run.py: secrets, privacy] --> J[scripts/junit-report.py]
        J --> RD[test-runs/id: summary.md, results.xml, logs, screens]
    end
    subgraph M[the owner's Mac]
        S --> MT[scripts/mac-tests.sh in the clone]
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
| `summary.md` | date, commit, environment, totals, the two checks' results, result per test |
| `results.xml` | JUnit XML merged from every suite, for tools |
| `environment.txt` | the core's commit, Swift, the OS; with a Mac half, macOS, Xcode and the simulators |
| `logs/swift-linux.log` | the container's build and test output |
| `logs/<test>/hub.log`, `agent.log`, `relay.log` | one directory per end-to-end test |
| `logs/ui/hub.log`, `agent.log` | the UI run's throwaway hub |
| `mac/logs/` | `xcodegen`, `swift-macos`, `xcodebuild-*` and each simulator's console log of the app |
| `mac/screens/<simulator>/<step>.png` | a screenshot per step of the UI tests |
| `secrets-check.txt` | s14: the run's tokens and keys searched in every file of the run |
| `privacy-check.txt` | s16: the deny-list and Mac home paths searched in every file, and the workflows read for a runner of the owner's |
| `mac-status.txt` | whether the Mac half ran and whether the poses ran, a `WARNING` line for each that did not; it is the summary's *The Mac* |
| `ui-skipped.txt` | when the Mac half did not run, and why |

## The Mac

How a run reaches the Mac, what it needs there and what it never does
there is in [features/mac.md](features/mac.md).

## Recording runs

Every run on `main`, and each feature's final run, is recorded as a
**test run**: a GitHub issue labelled `test-run`.

- Title: `Run <run id>: <passed|failed> @ <commit>`, labels `test-run`
  and `run:passed` or `run:failed`.
- Body: result, commit, totals, where the logs are, then the run's
  `summary.md`.
- A green run is closed at once; a red one stays open until the fix
  lands and links back to it.

`scripts/record-run.sh <run directory>` creates the entry. It is run
only after `scripts/check-run.py` found nothing: a summary made on the
Mac's output is never posted unread.

## CI

Two workflows, both on GitHub's own runners, for every push to `main`
and every pull request. Neither holds a secret, and neither names a
runner of the owner's. Every step has its own time limit.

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
  deletes. Then `scripts/check-run.py` searches the run directory, and
  only a clean one is kept as an artifact (results, logs, screenshots)
  for 30 days. A newer push cancels a run it supersedes.

The hosted simulators are several times slower than a Mac on a desk.
The job boots each one twice and launches the app once before the
tests (`MUXWAY_WARM=1`), the tests' waits are 40 s, and the tests
resolve an element from one snapshot of the app's tree, never with
`firstMatch`: a first-match query asks the app's main thread about one
element and one attribute at a time, and on the hosted runner such
walks timed out ("Timed out while evaluating UI query").

The job takes about fifty minutes, most of it the simulators; its
build-and-test step has 75 minutes. A step that runs into its limit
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

**What the macOS job does not do.** The two UI tests that work on
real panes need a throwaway hub, an agent and tmux; the hosted image has
no tmux and the job installs nothing unpinned, so they are skipped
there. The hub is covered end to end by the Linux job, and those UI
tests by a round on the owner's Mac (`scripts/mac-run.sh`, through a forwarded
loopback port). It cannot set iPhone Duo's hinge (Xcode 27.2), so the
open and part-folded Duo never run there. Nothing is signed anywhere in
CI.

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
every configuration the run has; `MUXWAY_ONLY=open` only the two poses.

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
