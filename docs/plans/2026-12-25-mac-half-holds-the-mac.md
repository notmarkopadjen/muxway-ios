# Feature: the Mac half holds the Mac alone and does not hang on a connection

> The owner's go-ahead of 2026-12-25 on issue #66 (*"do all as
> recommended"*), which is this plan's approval and answers its four
> open decisions.

## 1. Goal

The owner, at the Mac while a run was going on it: *"Wait, I'm
actually using it now. How can we make this better?"*

Over two days the Mac half of a round was started six times for one
pull request and came back whole twice. A lost connection left the run
going on the Mac, unseen; the next round was started on top of it,
while the owner worked there; the load average passed 600 and the disk
filled. So: one run at a time, a run that lives without the connection
that started it and is collected when it ends, an end for a run nobody
waits for, and a run that is light enough for a Mac in use.

Out of scope: keeping the Mac awake (the owner declined `caffeinate`),
freeing its disk, and GitHub's hosted runners.

## 2. Design

`docs/features/mac.md`, *One run at a time, and none that hangs on a
connection*, is the description; its sequence diagram is the flow.

- `scripts/mac-hold.sh` (new, runs on the Mac): `start`, `status`,
  `stop` by run id; the lock `test-runs/.running`; the run detached in
  a session of its own, in the background class.
- `scripts/mac-run.sh`: asks whether the Mac is free before anything is
  copied; the hub's forward as a connection of its own; polls; the
  deadline; ends the run on an interrupt; copies back in several tries.
  Exit 75 for a run that was not started.
- `scripts/mac-tests.sh`: `MUXWAY_LIGHT=1`.
- `scripts/e2e.sh`: exit 75 is a warning; the self-test is part of the
  suite.
- `FlowTests`: the three tests against the hub skip, saying so, when
  nothing listens on the forwarded port.

```mermaid
stateDiagram-v2
    [*] --> Asked: is a run going there?
    Asked --> NotRun: one is, or no answer
    Asked --> Started: free
    Started --> NotRun: held meanwhile, or the disk nearly full
    Started --> Running: the lock is this run's
    Running --> Running: status asked (an answer, or none)
    Running --> Done: a status is there
    Running --> Ended: the deadline, or an interrupt here
    Done --> Collected: copied back, removed there
    Ended --> Collected
    NotRun --> [*]: exit 75, the round warns
    Collected --> [*]
```

The decisions, as recommended: a run past its deadline is ended, not
left to be collected later; background priority always; 90 minutes for
a full run and 20 for the light one; an agent asks before a full Mac
half when the owner may be at the Mac and runs the light one unasked
(AGENTS.md section 6).

Against the issue's draft: the hub's tests are **not** run first.
XCTest orders a class's tests by name, and a separate `xcodebuild` for
three tests would launch every configuration twice. They are skipped
by name when the link is down, and the log says when it dropped.

## 3. Protocol and API changes

None.

## 4. Security analysis

- **What an attacker gains.** Nothing new: the same SSH destination
  from the environment, the same clone, nothing installed, no setting
  changed.
- **What is ended and deleted.** Only the run's own: processes by the
  session `start` made (a signal to that process group, whose leader
  the lock names), simulators by `muxway-<run id>-` in their names.
  Never by a name that could match the owner's own `xcodebuild`.
- **Input on a command line.** The run id and the clone path are
  checked against plain characters, and so is every value handed to
  the Mac's script: one that is not plain words is refused before any
  connection (the self-test's `s19`).
- **The lock** holds an id, a process id and a time; what is read back
  from it is cut to plain characters before it is printed.
- **The hub's token** still reaches the Mac in a file and is on no
  command line; the forward still binds loopback on both ends.
- **Logged:** times, steps, counts of unanswered questions. No secret.

## 5. Privacy check

The self-test's Mac is `mac.example.com` and a temporary directory.
No tracked file names the machine. What is copied back is scrubbed by
`scripts/mac-tests.sh` and searched by `scripts/check-run.py` as before.

## 6. Test plan

| # | Test | Kind | Expected |
|---|------|------|----------|
| 1 | `s19` a value that is not plain words | script, security | refused, nothing runs there |
| 2 | the deadline | script | the run's child ended, its two simulators deleted; a bystander process, another run's simulator and the Mac's own left alone |
| 3 | an interrupt here | script | the run ended there, the lock gone |
| 4 | a second run while one holds the Mac | script | exit 75, names the holder, the clone not moved |
| 5 | a stale lock | script | cleared, the run goes on |
| 6 | no answer to "is a run going?" | script | exit 75, nothing started |
| 7 | three status questions unanswered | script | counted in the log, the run comes back whole |
| 8 | a full disk | script | exit 75, says how much is free, no lock |
| 9 | the light run | script | one simulator, no pose, says so |
| 10 | a run that fails | script | its status, not the script's |
| 11 | the light run on the owner's Mac | by hand, once | builds, the app's unit tests pass, the lock is gone after |
| 12 | a full run on the owner's Mac with the link cut in the middle | by hand, once, when the owner says | comes back whole |

## 7. Documentation

`docs/features/mac.md`, `docs/testing.md`, `AGENTS.md` sections 6 and 7.

## 8. Implementation steps

1. `mac-hold.sh`, `mac-run.sh`, the light run, `e2e.sh`, the self-test,
   the hub tests' skip.
2. The docs and this plan.

---

## Review (after implementation)

- [x] Diff matches the plan. Deviation, said in section 2: the hub's
      tests are skipped by name when the link is down, not run first.
- [x] Security rules (AGENTS.md section 2) hold: nothing installed, no
      setting changed, only the run's own processes and simulators
      ended, values checked before they reach a command line.
- [x] Privacy check passed: `scripts/prepush-check.sh` clean and diff read
- [x] Docs and diagrams updated

Found in review and fixed: an interrupt that arrived between the
start and its acknowledgement left the run going on the Mac. The run
counts as started from the moment the start is sent.

Not measured: how much longer a full Mac half takes in the background
class. The light one took two and a half minutes.

## Test run

Local runs on commit `b1d9a51`, the owner's Mac in reach:

- `20261225-220239-b1d9a51`, the light Mac half: Linux 503 tests, none
  failed, one skipped as before; the scripts' self-test, 11 of 11; on
  the Mac the build and the app's 22 unit tests, in 152 seconds. The
  lock, the run's directory and its simulator were gone afterwards.
- `20261225-220854-b1d9a51`, the light Mac half with one test against
  the throwaway hub: it ran and passed, so the link check lets a test
  through when the hub is in reach.

**Not run:** a full Mac half with these scripts (test 12, the link cut
in the middle): it is heavy on a Mac in use and waits for the owner's
word. The skip of a hub test with the link down has been read, not
seen: no run lost its link. The UI tests on the folded Duo and in the
poses are untouched by this change and were not run for it.

