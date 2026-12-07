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
| UI tests | a Mac (the owner's, and GitHub's hosted macOS runner), an iPhone and an iPhone Duo simulator | XCUITest (`FlowTests`): against the fixture hub everywhere, and on the owner's Mac one test against the run's throwaway hub through a forwarded loopback port |
| What only a device has | the owner's iPhone Duo and Apple Watch | by hand: see *Not covered by any run* |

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
core (`MUXWAY_CORE`, default `../muxway`). With `MUXWAY_MAC` set to the
Mac's SSH destination it also runs the Mac half; without it that half is
skipped and the summary says, in those words, that the app was neither
built nor run. The destination is the owner's and is read from the
environment only: it is in no tracked file.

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

**What the macOS job does not do.** The one UI test that types into a
real pane needs a throwaway hub, an agent and tmux; the hosted image has
no tmux and the job installs nothing unpinned, so that test is skipped
there. The hub is covered end to end by the Linux job, and that UI test
by a run on the owner's Mac (`scripts/mac-run.sh`, through a forwarded
loopback port). Nothing is signed anywhere in CI.

## Not covered by any run

Listed so nobody takes a green run for them: iPhone Duo's unfolded and
part-folded poses (the simulator's hinge moves only by hand), one-handed
reach on the outer display, Split View beside another app, the Local
Network prompt, a notification on a Lock Screen and on the wrist, the
background refresh's timing, a paired real watch, double tap, a
complication on a real face, the Smart Stack, the camera's scanner,
signing, and VoiceOver by ear.
