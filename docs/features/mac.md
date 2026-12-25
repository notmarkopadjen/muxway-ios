# The Mac

The app, the watch app and the UI tests can only be built and run on a
Mac. GitHub's hosted macOS runner is the gate on every pull request
(`.github/workflows/mac.yml`, see [testing.md](../testing.md)). The
owner's own Mac, in use, reached from the development machine over SSH,
is part of **every test round that can reach it** (the owner's rule of
2026-12-07, no approval per run): it adds the UI tests against a
throwaway hub, and iPhone Duo open and part-folded. A round that cannot
reach it warns, names what was skipped and carries on. This page is the
contract for that Mac.

## How a run reaches it

```mermaid
sequenceDiagram
    participant L as Linux: scripts/mac-run.sh
    participant M as Mac: the clone under ~/sources
    participant S as Simulators
    L->>M: is a run going here? (the lock, before anything is copied)
    M-->>L: free
    L->>M: scp a git bundle of the commit (never through GitHub)
    L->>M: ssh: git fetch the bundle, checkout --detach
    L->>L: scripts/test-hub.sh start: hub, agent, tmux on loopback
    L->>M: ssh -N -R 127.0.0.1:port:127.0.0.1:port (made again when it drops)
    L->>M: scripts/mac-hold.sh start id
    M->>M: the lock; scripts/mac-tests.sh id, detached, behind the Mac's own work
    M-->>L: started
    loop every 30 s, until a status or the deadline
        L->>M: scripts/mac-hold.sh status id (a connection of its own)
        M-->>L: running: "duo: tests" (or no answer: asked again)
    end
    M->>M: scripts/xcodegen.sh, swift test, xcodebuild build-for-testing (unsigned)
    M->>S: simctl create muxway-id-phone, muxway-id-duo
    M->>S: xcodebuild test-without-building
    S-->>L: the app under test: http://127.0.0.1:port (forwarded)
    M->>S: simctl shutdown, delete
    M->>M: replace the home path and the machine's names in every text file
    M->>M: status written, lock removed
    L->>M: scripts/mac-hold.sh status id
    M-->>L: done 0
    M-->>L: scp test-runs/id back, then remove it there
    L->>L: scripts/test-hub.sh stop
```

- `MUXWAY_MAC` is the SSH destination and `MUXWAY_MAC_DIR` the clone
  (default `sources/muxway-ios` under the account's home). Both come
  from the environment or, where it does not set them, from `.env.mac`
  at the top of the checkout on the development machine (ignored by
  git); neither is in a tracked file.
- Before anything is copied, `scripts/e2e.sh` asks the Mac for nothing
  but an answer (`ssh … true`, batch mode, a timeout of seconds). No
  answer: no Mac half, a warning, and the round goes on.
- The commit arrives as a bundle and is fetched from that file. The
  clone's `origin` there is no remote worth the name (a bundle path
  long gone): nothing may rely on `git fetch origin` on the Mac.
- The forward binds loopback on both ends and is a connection of its
  own, made again whenever it drops while the run lasts.
  The simulator shares the Mac's loopback, so the app reaches the test
  hub at `http://127.0.0.1:<port>`, which `HubUrl` accepts in a debug
  build only. The Mac needs neither Go nor tmux and nothing of the hub
  exists on it.
- The throwaway token travels as a file with the run's directory, is
  read by the script and deleted, and is on no command line.

## One run at a time, and none that hangs on a connection

A full Mac half boots up to four simulators and builds twice. On
2026-12-25 two of them ran on the Mac at once while the owner worked on
it: the first had lost its connection and gone on unseen, the second
was started on top of it. The load average passed 600 and the disk
filled. Since then:

- **A lock.** `scripts/mac-hold.sh start` writes `test-runs/.running`
  in the clone (the run's id, its leading process, when it began) and
  the run removes it when it ends. `scripts/mac-run.sh` asks before it
  copies anything: a run is there, and this one is not started; no
  answer is not "nothing is running", and this one is not started
  either. A lock whose process is gone is removed by whoever finds it.
- **Detached.** The run is started in a session of its own and returns
  at once. `mac-run.sh` asks for its status every 30 seconds over
  connections of their own, each with a timeout. A question that gets
  no answer is asked again and is written into `logs/mac-run.log`; it
  is not the run's failure. The results are copied back when the status
  is there, in up to five tries.
- **A deadline.** A run still going after 90 minutes (the light one 20;
  `MUXWAY_MAC_DEADLINE`, in seconds) is ended there, and so is a run
  whose `mac-run.sh` is interrupted here: the processes of the run's
  own session and the simulators named `muxway-<run id>-…`. Nothing
  else on the Mac is signalled or deleted. Where the Mac cannot be
  reached to end it, the log says that the run may still be going.
- **Behind the Mac's own work.** The Mac half runs in the background
  class (`taskpolicy -b`), so what the owner is doing goes first;
  `MUXWAY_MAC_PRIORITY=normal` asks for the usual priority. The
  simulators are the system's own processes and are not slowed by it.
- **The light run**, `MUXWAY_MAC_LIGHT=1`: the build, the app's unit
  tests and the UI tests `MUXWAY_TESTS` names, on the iPhone simulator,
  no pose, no second build. It is what an agent runs unasked while the
  owner may be at the Mac.
- **Room.** With less than 10 GiB free in the clone's volume
  (`MUXWAY_MAC_FREE_GIB`) no run starts, and the round's warning says
  how much is free. Nothing is deleted to make room.
- **The three tests against the throwaway hub** reach it through the
  forward. Where nothing listens on the forwarded port when one of them
  starts, it is skipped, saying *not run: no link to the hub*, and the
  log says when the forward dropped. They are not run first: XCTest
  takes a class's tests in the order of their names.

Before it starts, `mac-run.sh` prints what the run will do there: the
configurations, the poses, and the deadline.

## What it needs there

Xcode 27.1 or later with the iOS 27 simulator runtime (the one for
iPhone Duo included), and the watchOS 27 runtime to *run* the watch app
(building it needs only the SDK). XcodeGen is built from its pinned
source into `tools/` inside the clone by `scripts/xcodegen.sh`, with the
Mac's own Swift; nothing is installed on the machine.

For iPhone Duo open and part-folded (`MUXWAY_DUO_POSES=open,half`, a
round's default) it also needs Xcode 27.3 beta and the iOS 27.3 simulator runtime, both
the owner's to download; `MUXWAY_MAC_XCODE_BETA` is that Xcode's path
on the Mac. It is used through `DEVELOPER_DIR` for the run's own
commands, and the selected Xcode stays as it is. Without them the
poses are skipped with a warning; the rest of the Mac half runs.

A round is the packages' tests on macOS, the watch app's build, iPhone
18 Pro, the folded Duo, and the two poses. `MUXWAY_CONFIGS` names a
part of the first four (`package`, `watch`, `iphone`, `duo`), which is
how the hosted workflow runs the two simulators as two jobs;
`MUXWAY_COMPARE=1` adds the iPhone and the folded Duo on the iOS 27.3
runtime, which two rounds showed to behave as 27.2 does and a round no
longer runs by default.

## What a run never does there

- It works only in the clone. It installs nothing, downloads nothing
  and changes no setting.
- It creates only simulators of its own, named `muxway-<run id>-…`, and
  deletes them; it touches no other simulator. In its own simulators it
  marks the keyboard's introduction card as seen (in the simulator's
  preferences, never the Mac's): the card covered the keys at a test's
  first keystroke and swallowed the text it typed.
- It builds unsigned for the simulator and never touches a signing
  identity, a keychain, a team or a provisioning profile.
- One run at a time, held by a lock (above). No run is scheduled; each
  is part of a test round started by hand or by the owner's agent.
- It ends only its own: the processes of the session it started and
  the simulators with its id in their names.
- No GitHub Actions runner is ever registered on it: this repository is
  public, and a runner there would let a workflow, and in the worst
  case a pull request, run code on a personal machine and print its
  names into public logs.

## Privacy of a run

A build log and a result bundle carry the account's name and paths.
`scripts/mac-tests.sh` replaces the home path and the machine's names in
every text file before anything is copied back, the result bundles are
turned into JUnit XML and removed there, and `scripts/check-run.py`
searches the whole run directory for Mac home paths and the local
deny-list before a run may be recorded. Screenshots show a simulator and
synthetic content only.

**The owner's own identifiers stay out of a run.** The clone on the Mac
may hold `Config/Local.xcconfig` (below), which `Config/Base.xcconfig`
reads last. A test round must neither build with it nor write it into a
log, so every `xcodebuild` of `scripts/mac-tests.sh` and
`scripts/mac-hinge-proof.sh` passes the placeholders on its command
line, where they win over any xcconfig (`MUXWAY_BUNDLE_ID=com.example.muxway`,
`MUXWAY_APP_GROUP=group.com.example.muxway`, `DEVELOPMENT_TEAM=ABCDE12345`
(the placeholder: with the team empty, Xcode took the team of the account
signed in to it for the simulator's `application-identifier` and wrote it
into the build log, which the check below found on 2026-12-07 and 08),
`PROVISIONING_PROFILE_SPECIFIER=` empty, `CODE_SIGN_STYLE=Manual`,
`CURRENT_PROJECT_VERSION=1`; the simulator build is signed ad hoc, `-`,
as before). After the tests, on the Mac and before anything is copied
back, every value of the file (identifier, group, team, profile) is
searched for in every file of the run. A finding names the files and
never the value, fails the run as `s17_nothingOfLocalXcconfigInTheRun`,
and the value is replaced in those files; `local-config-check.txt` says
how many values were searched and whether any was found. The script
reads the file and never prints, logs or copies it, and never changes
it.

## What the owner does by hand

Signing, with the owner's own Apple account in Xcode; installing on the
real iPhone Duo and Apple Watch; downloading simulator runtimes; and
everything a simulator does not have. The owner's bundle identifier and
team go into `Config/Local.xcconfig`, which is ignored by git:

```
MUXWAY_BUNDLE_ID = <your identifier>
DEVELOPMENT_TEAM = <your team>
CODE_SIGN_STYLE = Automatic
```

Archiving and uploading to TestFlight, with the capability the owner's
identifiers need, is in [testflight.md](testflight.md).
