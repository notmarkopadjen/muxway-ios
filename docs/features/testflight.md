# A build for TestFlight

Two ways to TestFlight: by hand from Xcode (the owner's steps below), or
by the pipeline: the last job of `.github/workflows/ci.yml`, which
archives the app signed and uploads it for every pull request from a
branch of this repository, every push to `main`, and by hand, **after
the Linux and the macOS tests passed** (the owner's decision of
2026-12-08). The owner's Apple account, team, keys and certificates
never enter the repository or a log: by hand they stay in Xcode, and in
the pipeline they are the repository's secrets.

```mermaid
flowchart TD
    A[Config/Local.xcconfig: your identifier, your team, a build number] --> B[scripts/xcodegen.sh]
    B --> C[Xcode: scheme Muxway, Any iOS Device]
    C --> D[Product, Archive]
    D --> E[Organizer: Validate App]
    E --> F[Organizer: Distribute App, TestFlight and App Store, Upload]
    F --> G[App Store Connect: the build finishes processing]
    G --> H[TestFlight: an internal group, the build added to it]
    H --> I[the TestFlight app on the iPhone installs it, the watch app with it]
```

## What an archive holds

One iOS app with everything inside it:

| Bundle | Identifier | Where in the archive |
|---|---|---|
| the iPhone app | `<your identifier>` | `Muxway.app` |
| the iPhone's widgets | `<your identifier>.widgets` | `Muxway.app/PlugIns/MuxwayWidgets.appex` |
| the watch app | `<your identifier>.watch` | `Muxway.app/Watch/MuxwayWatch.app` |
| the watch app's widgets | `<your identifier>.watch.widgets` | `…/MuxwayWatch.app/PlugIns/MuxwayWatchWidgets.appex` |

The packages are linked into the four binaries; there is no framework to
sign. All four take their version (`MARKETING_VERSION`, 0.1.1) and build
number (`CURRENT_PROJECT_VERSION`) from `Config/Base.xcconfig`, so they are
always equal, as App Store Connect requires.

## The owner's steps

1. **`Config/Local.xcconfig`** (ignored by git; never committed):

   ```
   MUXWAY_BUNDLE_ID = <your identifier, e.g. com.example.muxway>
   DEVELOPMENT_TEAM = <your team, e.g. ABCDE12345>
   CODE_SIGN_STYLE = Automatic
   CURRENT_PROJECT_VERSION = 1
   ```

   App Store Connect takes each build number of a version once. For the next
   upload raise `CURRENT_PROJECT_VERSION` in this file (2, 3, …); no committed
   file changes. `MARKETING_VERSION` stays in `Config/Base.xcconfig` and is
   changed there, in a commit, when the version itself changes.
2. **In App Store Connect**, once: an app record for `<your identifier>`
   (My Apps, +, New App, iOS). The watch app and its widgets need no record of
   their own.
3. **`scripts/xcodegen.sh`**, then open `Muxway.xcodeproj`.
4. **Capabilities.** With automatic signing Xcode registers the four
   identifiers. One capability is needed, and it is the thing to look at first
   if signing fails:

   | Identifier | Capability | Value |
   |---|---|---|
   | `<your identifier>` | App Groups | `group.<your identifier>` |
| `<your identifier>.widgets` | App Groups | `group.<your identifier>` |
   | `<your identifier>.watch` | App Groups | `group.<your identifier>` |
   | `<your identifier>.watch.widgets` | App Groups | `group.<your identifier>` |

   The group is how each app hands its board to its widgets (the iPhone's
since the plan of 2026-12-09: a fourth identifier and the capability on
the iPhone app, which the first signed build after it has to register). If Xcode
   does not register the group by itself, create `group.<your identifier>` in
   the developer account (Identifiers, App Groups) and enable App Groups with
   it on the identifiers of the table; then let Xcode fetch the profiles again.
5. **Archive:** scheme *Muxway*, destination *Any iOS Device (arm64)*,
   Product, Archive.
6. **Validate, then upload:** in the Organizer, *Validate App*, then
   *Distribute App*, *TestFlight & App Store*, *Upload*. The export
   compliance question does not come up: the app declares
   `ITSAppUsesNonExemptEncryption` false (it uses only the system's TLS).
7. **Internal testing:** when the build has finished processing, add it to an
   internal group in TestFlight (the owner's own account is enough), and
   install it with the TestFlight app. The watch app is offered on the paired
   watch from the iPhone's Watch app.

## From the pipeline

`scripts/testflight.sh` does the work on GitHub's hosted macOS runner:
it writes the owner's identifier, team and a build number into
`Config/Local.xcconfig`, generates the project, archives with automatic
signing authorised by an App Store Connect API key
(`-allowProvisioningUpdates -authenticationKey…`), and exports with
`destination` `upload`, so Xcode signs the upload with a cloud-managed
distribution certificate and sends it to App Store Connect. The build is
for internal testing only (`testFlightInternalTestingOnly`).

```mermaid
sequenceDiagram
    participant G as GitHub (hosted macOS)
    participant S as scripts/testflight.sh
    participant X as xcodebuild
    participant A as App Store Connect
    G->>S: secrets as variables, build number
    S->>S: key to a private temporary directory, Local.xcconfig
    S->>X: archive, automatic signing, API key
    X->>A: profiles for the four identifiers
    S->>X: exportArchive, destination upload
    X->>A: the signed build
    S->>S: key, keychain and Local.xcconfig deleted
```

**The secrets**, in the repository's settings (Secrets and variables,
Actions):

| Secret | What |
|---|---|
| `ASC_KEY_ID` | the App Store Connect API key's id |
| `ASC_ISSUER_ID` | the key's issuer id |
| `ASC_KEY_P8` | the key itself: the `.p8` file's text, or base64 of it. A key with the *App Manager* role at least; *Admin* if Xcode has to register identifiers or the app group |
| `APPLE_TEAM_ID` | the team |
| `MUXWAY_BUNDLE_ID` | the app's identifier (the watch's and the widgets' follow from it) |
| `SIGNING_CERT_P12`, `SIGNING_CERT_PASSWORD` | optional: an *Apple Development* certificate as base64 of a `.p12`, and its password. Without it Xcode makes a development certificate on each runner to sign the archive, and the account's limit of those can run out |

**Shipping without the tests, by hand.** Run `ci` from the Actions tab (or `gh workflow run ci
--ref <branch> -f ship_without_tests=true`) with *ship without tests* ticked: the test jobs are
skipped and the upload runs at once. Only someone who can run workflows can tick it; a push or a
pull request never skips the tests. The owner's decision of 2026-12-09, for a fix wanted on the
phone while a test is still red.

**The build goes to a group by the pipeline.** A TestFlight group's
automatic distribution takes only builds uploaded from Xcode's Organizer
(the group's settings say *Automatic for Xcode Builds*), never one
uploaded by `xcodebuild` on a runner, even for a group made with the box
ticked (seen on 2026-12-08). So the job's last step,
`scripts/testflight-group.py`, waits until App Store Connect has
processed the build (up to forty minutes) and adds it to the internal
group named by the repository variable `TESTFLIGHT_GROUP` (default
`testers`, any case), through the App Store Connect API with the same
key. App Store Connect may answer `404` to that request for minutes (2 for build 15, more than 5 for build 18) after the build
turned valid (seen on 2026-12-09), so the step asks again every thirty seconds, forty times
(`TESTFLIGHT_ADD_TRIES`). It fails if there is no such group, the build does not process, or
the group never takes it, and then names whether the group is internal.
Neither the upload nor this step decides the run (the owner's decision of 2026-12-09, after
build 18 was uploaded and processed but the group answered `404` all ten times): each is
`continue-on-error`, so the job and the pull request stay green once the tests passed, and a
last step puts a warning in the run's summary saying which of the two failed. A build that
processed but missed its group can be added to it by hand in App Store Connect.
It uses only Python's standard library and the system's `openssl` (the
token is an ES256 JWT), writes the key to a private temporary file only
while it signs, and prints no secret.

**The build number is the workflow's run number**: TestFlight's
`0.1.1 (43)` is run #43 of `ci`, which names its commit and its log.
(Build 3 of 0.1.0 came from the first workflow, `testflight`, before the
upload waited for the tests; the version was raised to 0.1.1 so that
`ci`'s numbers could start again at 1.) The version stays what `Config/Base.xcconfig` says until it is
raised there in a commit. App Store Connect takes only a higher build
number for a version than its last: if builds were uploaded by hand
with higher numbers, set the repository variable `MUXWAY_BUILD_BASE`,
which is added to the run's number. The app record in App Store Connect (step 2 below) must exist
first.

**What keeps the secrets in:** a pull request from a fork never runs the
job (and GitHub gives a fork's run no secret); `pull_request_target` is
not used; the checkout keeps no token; nothing the job makes is kept as
an artifact; the key is written under the runner's temporary directory
with a private mode and deleted with the keychain and
`Config/Local.xcconfig` however the script ends; xcodebuild's output
goes to a file, and only its last lines are shown on a failure, with the
team, identifier and key ids replaced (GitHub masks the secrets too).
Without the secrets the job says so in its summary and passes.

**Not verified:** the pipeline was written without a run: no secret was
set when it was added, and the hosted runner's first signed archive and
upload are still to be seen. Whether automatic signing on a fresh runner
needs `SIGNING_CERT_P12` is the first thing that run will tell.

## What the app asks the system for

| What | Why | Where it is declared |
|---|---|---|
| Camera | the connect code's scanner | `NSCameraUsageDescription` |
| Local network | a hub on the owner's own network | `NSLocalNetworkUsageDescription` |
| Microphone | recording a clip for the hub's transcriber, **not built yet** | `NSMicrophoneUsageDescription` is there ahead of the feature |
| Notifications | a question or a finished turn, local only | asked at run time; no key, no push entitlement |
| Background refresh | the list is refreshed now and then | `UIBackgroundModes` `fetch`, `BGTaskSchedulerPermittedIdentifiers` |
| The Keychain | a hub's token, this device only, not synchronised | the app's default access group; no entitlement |
| The `muxway://` scheme | a connect code opened as a link | `CFBundleURLTypes` |
| Preferences (`UserDefaults`) | settings; each app's board for its widgets | `PrivacyInfo.xcprivacy` in each bundle: reason `CA92.1` (the app's own) and `1C8F.1` (the app group) |

There is no push (`aps-environment`), no associated domain, no iCloud, no
Sign in with Apple, no HealthKit, no Face ID and no tracking. Each privacy
manifest declares no tracking and no collected data.

## A release build has no test hooks

Checked in the archive's binaries, not assumed:

- The launch arguments the UI tests use (`-fixture`, `-screen`, `-theme`,
  `-uitestHub`, `-uitestToken`, `-uitestReset`, `-debugRegions`,
  `-debugFrames`) are read in
  a debug build only; their names are not in the release binary.
- The fixture hub and the watch app's fixture board are compiled in a debug
  build only (`#if DEBUG`). Before that they were unreachable in a release
  build but present: their made-up panes were in the binary.
- A hub in the clear (`http://`) is accepted for loopback in a debug build
  only; a release build takes `https://` alone, and the app has no App
  Transport Security exception.

## What was verified, and what was not

Verified on the owner's Mac with Xcode 27.2, **unsigned**
(`CODE_SIGNING_ALLOWED=NO`), on 2026-12-07:

- `xcodebuild build` and `xcodebuild archive`, configuration Release,
  destination `generic/platform=iOS`: both succeed, for the iPhone app
  (iphoneos, arm64) with the watch app and its widgets (watchos, arm64)
  embedded where an iOS archive carries them. Neither the Release
  configuration nor the device SDKs had been built before.
- In the archive: the three `Info.plist` files (identifiers nested as App
  Store Connect requires, versions and build numbers equal, display names,
  `WKApplication` and `WKCompanionAppBundleIdentifier`, the widget
  extension's point, `CFBundleIconName`, the usage strings, no placeholder
  where a value is needed other than the identifier itself), the icons (1024
  by 1024, no alpha), a privacy manifest in each bundle, the dSYMs, and the
  binaries' strings as said above.

Not verified, because it takes the owner's account and a signature:

- Signing itself, and whether automatic signing registers the app group or
  the owner has to (step 4).
- *Validate App* and the upload: App Store Connect's own checks run on a
  signed build only. The list above was read from the unsigned products
  against what those checks are known to reject; it is not their verdict.
- Processing on App Store Connect, the install through TestFlight, and the
  watch app arriving on a paired watch.
- Anything on a real device: the camera's scanner, the Local Network prompt,
  notifications, background refresh, the Keychain item's protection class as
  the device reports it.
- The watch binary is arm64 alone, which is what Xcode 27.2 builds for
  watchOS 27; whether every watch the owner means to reach runs it was not
  looked at.
