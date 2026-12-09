# Feature: the iPhone and Apple Watch client

> The founding plan of `muxway-ios`. Status: **approved by the owner on
> 2026-12-06** (section 9), to be built as one pull request. Written on a Linux machine
> with no Swift toolchain and no Xcode: nothing in this plan was
> compiled or seen on a screen. The owner's Mac was asked for its
> versions and nothing else.

The owner's request, 2026-12-06: a feature clone of the Android phone app
and its watch companion, for iPhone Duo and Apple Watch, with Apple's
native controls and "specific emphasis on Duo design standards": if the
guidelines have a way to make tabs, use it, and the same for every
control. Then, the same day: the look is to be **retro and according to
the design at the same time**.

## 0. Sources, and how far each was read

Everything about iPhone Duo is newer than the writer's own knowledge, so
it is taken from Apple's pages as they stood on 2026-12-06 and marked:

- **[V]** read word for word today from Apple's own page (the page's
  published document, not a summary).
- **[T]** an Apple Tech Talk, on Apple's site, read through a tool that
  summarises the transcript: Apple's words at one remove. Quotes are as
  the tool gave them.
- **[M]** from the SDK as it was known before iOS 27, not read again
  today. To be confirmed by the compiler in the phase that uses it.
- **[?]** not found, or not verified. Named so nobody builds on it.

| Source | Mark |
|---|---|
| HIG, [Designing for iPhone Duo](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo) (new page, 2026-09-09) | V |
| [Preparing your app for iPhone Duo](https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo) | V |
| [`ArrangementView`](https://developer.apple.com/documentation/swiftui/arrangementview) and `ReservedRegion`, overview and availability (iOS 27.1) | V |
| HIG: [tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars), [tab views](https://developer.apple.com/design/human-interface-guidelines/tab-views), [sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars), [split views](https://developer.apple.com/design/human-interface-guidelines/split-views), [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), [layout](https://developer.apple.com/design/human-interface-guidelines/layout), sheets, lists, buttons, virtual keyboards | V |
| HIG: [materials](https://developer.apple.com/design/human-interface-guidelines/materials), [color](https://developer.apple.com/design/human-interface-guidelines/color), [typography](https://developer.apple.com/design/human-interface-guidelines/typography), [dark mode](https://developer.apple.com/design/human-interface-guidelines/dark-mode), [accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility), [branding](https://developer.apple.com/design/human-interface-guidelines/branding) | V |
| HIG: [designing for watchOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-watchos), [notifications](https://developer.apple.com/design/human-interface-guidelines/notifications), [complications](https://developer.apple.com/design/human-interface-guidelines/complications), [widgets](https://developer.apple.com/design/human-interface-guidelines/widgets), [gestures](https://developer.apple.com/design/human-interface-guidelines/gestures) (double tap), [Live Activities](https://developer.apple.com/design/human-interface-guidelines/live-activities) | V |
| Xcode 27.1 release notes: Swift 6.4, the iOS 27.1 and watchOS 27 SDKs, needs macOS Tahoe 26.6 or later; the Duo simulator's known issues | V |
| Tech Talks: [Prepare your app for iPhone Duo](https://developer.apple.com/videos/play/tech-talks/111461/), [Strike a pose with adaptive layouts on iPhone Duo](https://developer.apple.com/videos/play/tech-talks/111463/), [Design for iPhone Duo](https://developer.apple.com/videos/play/tech-talks/111466/), [Leverage multiple displays and scenes on iPhone Duo](https://developer.apple.com/videos/play/tech-talks/111464/) | T |
| swift.org's Linux install page: Swift 6.4.3, `swiftly`, the `swift` container image | T |
| What Safari, Files or any system app does for *document* tabs on Duo | ? |
| The Duo displays' sizes in points | ? (the page links to screenshot specifications, not read) |
| The owner's Mac, asked read-only on 2026-12-06 (`sw_vers`, `xcodebuild -version`, `-showsdks`, `swift --version`, `xcrun simctl list`): macOS 27.2.1 on Apple silicon, Xcode 27.2 with the iOS 27.2 and watchOS 27.2 SDKs, Swift 6.4.2, the device types *iPhone Duo* and *Apple Watch Series 11*; simulator **runtimes** only for iOS and watchOS 26.0 to 26.5 | V (the machine's own answers) |
| Driving the Duo simulator's poses from a script: `simctl`'s help on that Mac shows no option for a pose or a hinge | ? (not found; Device Hub's buttons are the documented way) |
| Whether GitHub's hosted macOS images carry Xcode 27.1 or later | ? (only matters if hosted runners are added later) |
| The App Review Guidelines | ? (not read; they matter only if the app is ever listed) |

Third-party summaries were not used for any claim below.

## 1. Goal

One person carries an iPhone Duo and wears an Apple Watch, and wants on
them what the Android phone and the Wear OS watch give: every hub's
panes, several of them on one screen, typing with the keys a phone lacks,
being told when an AI agent in a pane waits, answering from the
notification or the wrist.

**In scope.** Feature parity with `muxway-android` (`app`, `wear`,
`watchface`) as its `main` stands today, built from Apple's system
components so that the app follows iPhone Duo through its displays and
poses, themed in the family's retro look as far as those components
allow. An ordinary iPhone runs the same app: it is the Duo's outer
display without a fold.

**Out of scope.** iPad and Mac (the layout would adapt, nothing is tested
there); a listing in the App Store; anything the Android client leaves to
the web (minting tokens, address lists, sign-in with an identity
provider, the window view, observing a share); a new protocol version.
Push through Apple's servers is **not** part of parity as planned: it is
a change to the core and a question (section 9, Q5).

## 2. Design

### 2.1 What Apple asks of an app on iPhone Duo

| What | Apple's words, shortened | Mark |
|---|---|---|
| Two layouts, not one per pose | "Supporting the device's various poses doesn't mean designing a custom layout for each one: instead, use size classes". "A compact width layout for the outer display and a regular width layout for the inner display give you the fundamentals for every pose." | V |
| Size classes | Outer display: compact width, regular height in portrait, compact height in landscape. Inner display: regular in both. The inner display "doesn't honor supported interface orientations". No `userInterfaceIdiom`, no orientation, no `UIScreen.main` for layout. | V (the rule), T (the table) |
| Bars stand at the side | "toolbars, tab bars, and navigation controls that are typically at the top and bottom of the display move to the side". "The exception is the inner display in portrait, which has enough vertical space to keep standard horizontal bars." On the inner display "controls remain on the side in landscape". | V |
| Where the tab bar goes | It is one of the controls on the side, with the Dynamic Island, the status bar and the toolbar. In that column the toolbar's top items are at the top and "If you have a tab bar, it stays bottom aligned". On the inner display it may be shown as a sidebar instead (`defaultTabBarPlacement(.sidebar)`), which "isn't for every app" and "works best for information-dense apps". | V (side), T (bottom of the column, the sidebar) |
| Only the system's bars move | "check that you're using the bar support that navigation containers … provide", "instead of creating a custom bar". An item with a title and no icon, or with a custom view, "the system doesn't present it vertically". | V |
| Symbol and title | "Provide both a title and a symbol for each toolbar item that isn't text-only." Vertical: the icon. Overflow menu: icon and title. "Keep text-based buttons to a minimum." | V |
| Do not move the bars | "In general, don't override the default bar placement. The position of controls on the vertical axis is one of the core patterns of iPhone Duo." | V |
| Overflow | Items overflow bottom to top into the system's menu; `visibilityPriority` orders them; keep badged items visible longer; "Use the system overflow menu". | V |
| Tab bar or toolbar when short of room | Navigation-focused view: toolbar items overflow, the tab bar stays. Task-oriented view: "minimize the tab bar to preserve the toolbar actions" (`ToolbarVerticalCompressionBehavior`). | V |
| Controls stay with their content | "controls that affect the list of emails in Mail stay above the leading pane". In a split view the sidebar's and the content's bars are horizontal, the detail's vertical. | V |
| The same on both displays | "Keep functionality and the state of elements the same between displays … show an additional level of hierarchy on the larger inner display". Mail: a list or a message closed, both side by side open. | V |
| Reserved regions | The outer camera (always), the inner camera (while active), the folding region (while partly folded). A *division* divides a view; an *occlusion* covers part of it. The fold is "active when iPhone Duo is partially open, but inactive when it is fully open". | V |
| The fold | "Prefer a layout container that adapts automatically, like the split view". "In a grid-style layout, prefer an even number of columns". "Avoid extreme layout changes as people fold the device. Move only what's necessary". Scrolling content does not avoid the fold; buttons do. | V, T (scrolling) |
| Split views | Expand on the inner display, collapse to one pane on the outer; with the fold a split view goes to "an even 50/50 split". | V, T (50/50) |
| Arrangement views | `ArrangementView`: a primary and a secondary view, *split* (side by side when wide, stacked when tall) or *overlay* (stacked flat, side by side when folded). "Keep navigation outside of arrangement views". Not inside a navigation split view, a list or a scroll view. | V |
| Seated like a laptop | "Media can sit at the top, while tappable controls live on a stable base at the bottom"; the same controls in every pose. | T |
| Split View multitasking | Two apps share the inner display; each has its controls on its outer edge, so safe areas are asymmetric. | V |
| Several windows | Duo is the first iPhone with several scenes of one app, on the inner display only. | T |
| What to build with | The iOS 27.1 SDK (Xcode 27.1): the app reaches the screen edge and the bars lay out vertically. | V |

### 2.2 Tabs

The request names tabs. Apple has three things by that name, and they are
not the same thing.

| Apple's component | What Apple says it is for | Fits |
|---|---|---|
| **Tab bar** (`TabView`) | "navigate between top-level sections of your app". "Use a tab bar to support navigation, not to provide actions." On Duo the system moves it to the side and back. [V] | the app's sections |
| **Tab view** (the tabbed control over one area) | "Not supported in iOS … For similar functionality, consider using a segmented control instead." [V] | nothing here: a segmented control holds a handful of fixed choices, not a changing set of panes with states |
| **Sidebar / split view** | "top-level collections of content"; "persistently highlight the current selection in each pane that leads to the detail view". [V] | the panes: they are the content, not sections |

muxway's tab strip is a strip of **documents**: the open panes. iOS has
no system control for document tabs; what Apple's own apps do for them on
Duo was not found on any page read [?].

**Alternatives for the sections.**

1. **A system tab bar with four sections**: *Panes*, *Inbox*, *Messages*,
   *Settings*. *Inbox* carries the count of what waits as the tab's
   badge and *Messages* the count not looked at (Apple: "Use a badge to
   indicate that critical information is available"). On the outer
   display and the inner one in landscape the system stands it at the
   side by itself; in the pane view, a task, the tab bar minimises so
   the toolbar's actions stay.
2. The same as a **sidebar on the inner display** (`sidebarAdaptable`):
   sections on top, then the panes by host as the sidebar's own entries.
   One container for sections and panes; but panes come and go, and
   Apple asks that tabs are not hidden or disabled as content changes.
3. **No tab bar**: one split view, the inbox and the messages as sheets
   from toolbar buttons with counts, as Android has them. Closest to
   Android, furthest from "if there is a way to make tabs, do so".

**Recommended: 1.** It is the component Apple names for this, the one
the Duo guideline is written around, and the inbox's count becomes a
badge that is visible from everywhere, which is what `⚑ n` is for.

**Alternatives for the pane strip.**

a. **The sidebar is the strip.** In regular width (the inner display)
   the *Panes* section is a `NavigationSplitView`: the pane list in the
   sidebar, selection highlighted, the pane view in the detail. In
   compact width the list is the first screen and a pane is pushed.
   Nothing custom. Switching panes without the list: the swipe (as on
   Android), `Ctrl+]` / `Ctrl+[`, and a **title menu** on the pane
   view's title listing the strip's panes with their states.
b. **a, and a strip in the content layer.** Above the tiles, inside the
   pane view's own content (not in a bar, so the system's bars stay
   whole): a row of the open and awake panes that scrolls sideways,
   each a system button with the lens's symbol, the name, `✉ n`, painted
   when it waits; the minimised row likewise above the keys. It is what
   a tab can be dragged from into the tiles.
c. **A segmented control** in the toolbar, as the HIG suggests for tab
   views. It cannot hold more than a few panes, cannot be painted by
   state, and as a custom-width item it would not stand vertically.

**Recommended: b.** The strip carries what parity needs (the state of
every pane at a glance, the group's frame, the mail count, a drag
source) and none of that fits a title menu alone. It lives in the
content, where the theme is free and the guideline has nothing against
it; the sidebar and the title menu come with it for nothing. With the
sidebar showing on the inner display the strip is hidden, the sidebar
being it. Question Q3.

### 2.3 The feature inventory

*Android* is `main` of `muxway-android` today. **In flight** there: the
ear's first half ([#138](https://github.com/notmarkopadjen/muxway-android/pull/138))
and the December parity round
([#140](https://github.com/notmarkopadjen/muxway-android/pull/140):
brief answers from the watch, the desk not moving a view in use, the
directory's colour mark, *done* as a state, *held* on the host's word).
**Missing** there and open as issues: status cards (#125), `▦` with one
tile (#126), the tinted header and the glow of a waiting tile (#127,
#128, #129's rest), the empty tile for a new pane (#130), the list by
project and the colour pick (#134's rest), some of a window's panes
fitted as one (#135's rest), a chip dragged from the minimised row
(#137), the ear listening (#133's rest). Where the core's guideline has
decided one of these, iOS is built to the guideline when its surface
arrives (Q19).

Phases are those of section 8.

| # | Feature (Android) | iOS / watchOS | System component | Phase |
|---|---|---|---|---|
| 1 | Connect screen: hubs list, a token per hub, all in use | *Settings → Hubs*; with no token the app opens on it | `Form`, `List` with swipe to delete, `SecureField` for the token | 2 |
| 2 | Connect code (QR), `muxway://connect` | The same payload; scanned in the app or opened as a link | the system's data scanner (VisionKit) [M]; a URL scheme | 2 |
| 3 | Token in the Keystore (`Vault`) | Keychain, this device only, no sync | Security framework | 2 |
| 4 | URL rules (`HubUrl`), no redirects, 2 MiB cap | The same rules in `MuxwayProtocol`; ATS on | `URLSession`, App Transport Security | 1 |
| 5 | Preferences: every, lines, text, theme, effects, reflow, names, suggest, forget, a file opens with, notification text | *Settings*; *text* is relative to the system's text size; *theme* is the phosphor (amber, green), paper being the light appearance | `Form`, `Stepper`, `Picker`, `Toggle` | 2, then with each feature |
| 6 | Block screenshots (`FLAG_SECURE`) | No such switch exists on iOS: a cover over the app in the switcher, and the panes hidden while the screen is recorded or mirrored (Q10) | scene phase, the scene's capture state [M] | 3 |
| 7 | Assume a hardware keyboard, `abc` | Dropped: iOS hides its keyboard when a hardware one is attached (Q17) | — | — |
| 8 | Pane list: hubs, hosts, rows with lens glyph, name, place, word; offline hosts; errors per hub | The *Panes* section's list; the sidebar on the inner display | `List` with sections, `refreshable`, `searchable` | 2 |
| 9 | Tap opens, hold picks several, *open N side by side* | Tap opens; *Select* (edit mode) picks several, *Open side by side* in the bottom bar; a row's context menu has *Open beside* | `List` selection, `EditButton`, context menu | 2, 4 |
| 10 | `+ pane` under a window, `+ session` on a host | A row *New pane* under the window; *New session* in the host header's menu, a name asked | `Button` row, `Menu`, `alert` with a `TextField` | 4 |
| 11 | The desk row | The first row of a hub's section: *Desk · 2 panes · row · by web* | `List` row | 4 |
| 12 | Talk groups framed; `✉ n` on a row | Rows of a group share one tinted row background and a rule; `✉ n` is its own button on the row | row backgrounds, `Button` | 7a |
| 13 | `⚑ n` opens the inbox sheet | The *Inbox* section, its count the tab's badge and the app icon's | `TabView` badge, `List` | 5 |
| 14 | Inbox rows with a question's choices, *oldest*, parked panes last | The same rows; choices as buttons in the row; *Oldest* a toolbar item; swipe: *Later* / *Wake* | `List`, bordered `Button`s, swipe actions | 5 |
| 15 | Pane view: one pane fills the screen | The detail of the split view, or pushed in compact width | `NavigationSplitView` / `NavigationStack` | 3 |
| 16 | Tab strip painted with state, groups, `✉ n` | 2.2 b: the sidebar in regular width; a strip in the content in compact width; a title menu | `ScrollView` of `Button`s in the content; `Menu` on the title | 3 (strip), 7a (groups, mail) |
| 17 | `+` after the tabs: the add menu | A toolbar item *Add* (symbol and title) with the same entries in the same order | `Menu` with sections | 4 |
| 18 | Swipe to the next / previous pane | The same swipe across the body | gesture | 3 |
| 19 | Tiles: up to four, presets by count (`▦`), bars drag, equal shares | The same tree of splits (`Tiles` in the package); *Arrangement* a toolbar menu of the presets and *Equal shares* | own layout in the content; `Menu` with a `Picker` | 4 |
| 20 | Drag a header or a tab to swap, split, lay across | The same drops, with the system's drag and drop | `draggable`, `dropDestination` [M] | 4 |
| 21 | Zoom (`⊡`, double tap on a header) | Toolbar item *Zoom*; double tap on a header | toolbar item, gesture | 4 |
| 22 | Tile header: name, folder, status, word, size, `_`, `×`, `⇗ n`, changes count, choices | The same header drawn in the content, in the theme; `_` and `×` as buttons; the rest of the pane's actions in its menu | own row; `Menu`; `confirmationDialog` for close | 3, 4 |
| 23 | Pane menu (hold a tab or header): open beside, beside a partner, mail, share, across | A context menu on the strip's button, the sidebar's row and the tile's header | context menu | 4, 7a |
| 24 | Close a pane on its host, asked on the header `y n` | The system's confirmation, the action destructive: *Close the pane on alice-laptop* / *End session work* | `confirmationDialog` | 4 |
| 25 | Minimise (`_`): later; the minimised row above the keys | *Later* in the header, the menu and as a swipe; the row above the keys in the content; a *Later* group at the end of the sidebar | `Button`s in the content; swipe action | 5 |
| 26 | A tile shows its own pane or nothing, follows it by `pane_id`, closes when gone (`Follow`) | The same rules from the package | — | 3 |
| 27 | Warm-up like a tube | The same inside the tile, off with *effects* and with Reduce Motion | drawing in the content | 3 |
| 28 | The body: SGR colour kept, every other escape dropped (`Ansi`) | The same parser; rows as attributed text in the bundled monospace font | `Text` / `Canvas` in the content | 3 |
| 29 | Size: a writable pane follows its tile; window fit, zoom, *held*, *held by*, touched last wins | The same requests and rules; the cell is measured from the font at the *text* setting and the system's text size | — | 3 (one pane), 4 (window fits) |
| 30 | Pinch zoom, reflow, width scaling | The same | gestures | 3 |
| 31 | Tap is a click where the program has the mouse; drag is the wheel, or pages | The same | gestures | 3 |
| 32 | Copy a block (long press) | Long press: a menu with *Copy block* | context menu, the pasteboard | 7b |
| 33 | Links: http(s), OSC 8, inbox files, paths under preview roots | The same grammar; opened by the system | `openURL`, the in-app browser sheet [M] | 7b |
| 34 | The file sheet: image, text, Markdown, PDF, download, *open* | A sheet: Quick Look for what the system shows, the app's own renderer for Markdown in the theme; *Share* hands the file on | `sheet`, Quick Look, `ShareLink` | 7b |
| 35 | Changes: `⎇` counts, the changes sheet, the diff | The same, as a sheet with a tree | `sheet`, `List` with disclosure groups, a segmented `Picker` for diff / file | 7b |
| 36 | Shell helper: names on the screen are links; a file opens with | The same | gestures in the content | 7b |
| 37 | Key row: `Esc` … `Enter`, tinted by group | A row above the system keyboard while it is up and at the bottom of the view otherwise, scrolling, `Esc` and `Enter` pinned | the keyboard's accessory toolbar (`ToolbarItemPlacement.keyboard`) [V names the placement]; the same row in the content when the keyboard is down | 3 |
| 38 | The text line, six rows, `type`, send | A text field that grows to six lines; *Send* the prominent button; *Type without Enter* in its menu | `TextField` (vertical axis) [M], `Button`, `Menu` | 3 |
| 39 | — (a soft keyboard composes words) | The line's field has autocorrection, capitalisation, smart quotes and smart dashes **off**: a corrected `--` is a wrong command | text input traits | 3 |
| 40 | Command row per program, the last sent lines | The same row in the content above the line, the same lists | `ScrollView` of `Button`s | 3 |
| 41 | Completion row, the ghost word | The same; the ghost is taken with a tap, a swipe right, `→` in the key row, `Right` on a hardware keyboard | content | 7c |
| 42 | `⌨` the full keyboard board | A custom input view in place of the system keyboard, which Apple describes for an app's own data entry (Numbers) [V] | custom input view | 7c |
| 43 | `◉` the microphone, the hub's transcriber | The same: hold or tap, a 16 kHz mono WAV to the hub, the words on the line | `Button`, AVFoundation | 7c |
| 44 | Hardware keyboard: named keys, direct typing, `Ctrl+]` / `Ctrl+[` | The same; the app's chords are listed by the system when Command is held | key commands, key presses [M] | 7c |
| 45 | Files: paste, `⇪` picker, share from another app | Paste; a menu with *Photos*, *Files*, *Camera*; a share extension listing the writable panes | `PhotosPicker`, `fileImporter`, share extension [M] | 7b |
| 46 | Mail sheet, messages sheet, mail back | A sheet per pane; the *Messages* section | `sheet`, `List`, `TextField`, `Picker` for the target | 7a |
| 47 | Share a pane: link and password once, lifetime, revoke | A sheet; the lifetime a segmented picker; the link sent with the system's share sheet and shown as a code | `Form`, `Picker` (segmented), `ShareLink`, Core Image's QR generator [M] | 7a |
| 48 | Pane names: the name sheet, the folder | The same sheet; *Rename* in the pane's menu | `sheet`, `Form` | 7a |
| 49 | The directory's colour mark (in flight on Android) | The same mark `▌` on a row, a strip button and a header | content | 7a |
| 50 | Lenses: every harness named, three states and later, Claude Code's reshaping, the marks | The same package code; the marks drawn as shapes; states as a symbol and the word | `Shape`s, custom symbols | 2 (states), 3 (reshape) |
| 51 | Desk: read, written half a second after a change, followed | The same | — | 4 |
| 52 | Notifications: one per waiting pane, a question's choices as actions, tap opens the pane | The same content and actions, as local notifications; *Open* first, then the choices (Q9) | UserNotifications: categories and actions | 5 |
| 53 | The ongoing *following panes* notification, *stop following* | No equivalent: iOS has no service to carry. See 2.5 | — | 5 / Q5 |
| 54 | Following panes while the app is closed | **Not possible the same way.** See 2.5 | — | Q5 |
| 55 | Notification text off by default | The same setting; previews also obey the system's own setting | — | 5 |
| 56 | Later: the fourth state everywhere | The same | — | 5 |
| 57 | The ear (in flight on Android) | See 2.5; asking through Siri and the iPhone's widget are `docs/plans/2026-12-09-standby-widget-and-siri.md` | — | 7d / Q12 |
| 58 | Admin section: the log tail, clients with *end* | *Settings → Admin*, for an admin token | `List`, swipe action *End*, `refreshable` | 7d |
| 59 | Help sheet: every gesture and key | *Settings → Help*; the hardware keys also in the system's own overlay | `List` | 7d |
| 60 | Status cards (missing on Android, #125) | With the guideline, when decided | — | 7d |
| W1 | Watch: the board, pane rows ranked | The watch app's list | `List`, `NavigationStack`; the Digital Crown scrolls | 6 |
| W2 | Watch: the pane screen, the tail in colour through the Claude lens | The same, the tail scrolled with the crown | `ScrollView` | 6 |
| W3 | Watch: the reply menu (choices, Claude's own, the common keys, *type…*, later / wake, *phone*) | The same list; *type…* is the system's own text input (dictation, scribble, keyboard); *phone* hands the pane to the iPhone | `List`, `TextField`, Handoff [M] | 6 |
| W4 | Watch: the microphone, a clip through the phone to the hub's transcriber | The system's dictation in *type…* first; the clip through the phone if wanted (Q12) | — | 6 / Q12 |
| W5 | Watch may answer: off by default, the phone's gate (`WatchGate`) | The same gate in the package, run by the iPhone app | WatchConnectivity | 6 |
| W6 | Five complications: pane 1 to 4, waiting | Complications in the circular, corner, inline and rectangular families: the summary (`?2`, the proportion as a gauge), and the top rows in the rectangular one | WidgetKit accessory widgets | 6 |
| W7 | The tile | The Smart Stack widget (the rectangular one), with relevance while a pane waits [V: the Smart Stack takes rectangular widgets and relevance] | WidgetKit, RelevanceKit | 6 |
| W8 | The watch face (Watch Face Format) | **No equivalent**: watchOS has no third-party faces. The complications on any face, and the Smart Stack, are the substitute (Q8) | — | 6 |
| W9 | Problem states: no phone, no board, paused, stale | The same words in the list, the widget and the complications | — | 6 |
| W10 | Brief answers from the watch (in flight on Android) | The same field with a text | — | 6 |
| W11 | — | Double tap: the primary action of the pane screen opens the reply menu, never sends (Q9) | `handGestureShortcut` [V names it] | 6 |

### 2.4 The inner display: list and pane, tiles and the fold

```
 outer display, closed                    inner display, open flat (landscape)
┌───────────────────────────┬───┐        ┌────────────┬───────────────────────────┬───┐
│ [⟳ build][! review][logs] │ ‹ │        │ Panes      │ ┌ build ───┐ ┌ review ───┐│ + │
│ ┌ build · claude ───────┐ │ + │        │ ▸ home     │ │ $ make   │ │ ! permis… ││ ▦ │
│ │ $ make test           │ │ ▦ │        │  alice-…   │ │ ok       │ │           ││ ⊡ │
│ │ ok                    │ │ … │        │  ⟳ build   │ └──────────┘ └───────────┘│ … │
│ └───────────────────────┘ │   │        │  ! review  │ [☾ deploy]                │   │
│ [☾ deploy]                │ ▤ │        │    logs    │ [Esc][Tab][^C][↑][↓] [⏎]  │ ▤ │
│ [Esc][Tab][^C][↑]…  [⏎]   │ ⚑2│        │  Later     │ > ____________________    │ ⚑2│
│ > _________________       │ ✉ │        │  ☾ deploy  │                           │ ✉ │
└───────────────────────────┴───┘        └────────────┴───────────────────────────┴───┘
  bars at the side, by the system          sidebar (its bar on top) │ detail │ bars at the side
```

The sketch shows where the system puts the bars as the guideline
describes it; what it really draws is seen in the simulator in phase 2.

- **One hierarchy on both displays.** *Panes* is a `NavigationSplitView`:
  the pane list is the primary column, the pane view the detail. Closed,
  it collapses to the list and a pushed pane view; open, both show, as
  Mail's do. The state (which tiles, the focus, the line being typed,
  the scroll position) is one model, so opening and closing the device
  loses nothing.
- **Tiles are the app's own layout** inside the detail, the tree of
  splits every client shares. Apple's `ArrangementView` holds exactly
  two views and may not sit inside a navigation split view, so it is not
  what lays out up to four tiles.
- **The fold is a division, and the tiles respect it.** The layout asks
  for the reserved regions of its own view (the divisions, inactive ones
  included, so it knows a fold exists). While the fold is **active**
  (the device partly folded):
  - the tree's root divider that runs along the fold sits **on** it, as
    wide as the region, so no tile's content or header lies in the curve
    ("an even 50/50 split", "prefer an even number of columns");
  - a dragged share on that divider is kept and comes back when the
    device is flat again: only the divider moves, nothing is rearranged
    ("Avoid extreme layout changes");
  - with one tile, the body is scrolling text and stays across the fold;
    its header's buttons and the key row keep clear of it.
- **Seated like a laptop** (the fold lying across): the tiles take the
  part above the fold, and the minimised row, the keys, the command row
  and the line the part below, "a stable base". The controls are the
  same ones in the same order.
- **Occlusions.** The outer camera is the system's to avoid, since the
  bars are the system's. The inner camera is active only while the app
  uses it, which is the connect code's scanner alone: the scanner's
  frame keeps out of that region.
- **Split View multitasking** gives the app half the inner display with
  the bars on its outer edge: the layout reads only its own size class
  and safe area, so nothing else is needed.
- **On the watch** a split view "displays either the list view or a
  detail view as a full-screen view" [V]: the board, then a pane.

### 2.5 What iOS cannot do the way Android does

| Android | Why not on iOS | Substitute | Q |
|---|---|---|---|
| A foreground service holds the long poll for hours: notifications, the board for the watch, the ear | No such service. A suspended app runs nothing; background refresh comes when the system chooses, far too late for a question | **(a)** while the app is open or was a moment ago: the long poll and local notifications, honest about it in Settings (*follows while open*). **(b)** background refresh as a slow second net. **(c)** push through Apple's servers, sent by the hub: the only way to match Android; a core change (section 3) and an Apple Developer key. **(d)** a Live Activity (*2 waiting · 5 panes*) on the Lock Screen, the Dynamic Island and the watch's Smart Stack, which stays current only with (c) | Q5, Q6 |
| The ongoing notification, *stop following*, *hush* | No ongoing notifications | With (d), the Live Activity; without, a switch in Settings | Q5 |
| A notification's action sends a choice from the service | Actions exist, and may run in the background [M] | The same, checked against the last listing held, and a write only with the device unlocked [M]; *Open* is the first action so that a double tap on the watch opens and does not answer [V: "the system selects the first nondestructive action"] | Q9 |
| Wear OS Data Layer: the phone pushes the board to the watch at any time | WatchConnectivity delivers when both ends run; a suspended iPhone app pushes nothing | The watch **asks**: a message from the watch wakes the iPhone app [M], which lists, ranks and answers; complications and the Smart Stack refresh on the system's budget; with push, the watch shows the phone's notifications by itself | Q7 |
| The watch holds no token | Kept, as the default | Standing alone (a token of its own on the watch, read-only) is an alternative that works without the phone and puts a secret on the wrist | Q7 |
| The watch face | No third-party faces | Complications and the Smart Stack widget | Q8 |
| The watch's microphone clip to the hub's transcriber | Possible, but the system's dictation is on every text field of the watch | Dictation first | Q12 |
| The ear: the phone's speech engine speaks from the service | The app cannot speak while suspended | With push: the system's own announcing of notifications in a headset, a setting of the owner's device [M]. Without: speech while the app is open | Q12 |
| `FLAG_SECURE` | No public way to refuse a screenshot | A cover in the app switcher; panes hidden while the screen is captured | Q10 |
| Keystore key wrapping the token | The Secure Enclave holds keys, not a bearer token | The Keychain item itself, this device only, not synced, not in a backup that leaves the device; optionally behind Face ID | Q11 |
| Network security config: cleartext to `localhost` only; user CAs not trusted | App Transport Security refuses cleartext by default; iOS trusts a CA the owner installed **and** switched on by hand | `HubUrl` refuses everything but `https`, and `http` to loopback in a debug build only (a real iPhone has no route to a developer's loopback; the simulator shares the Mac's); the ATS exception exists in the debug configuration alone; no pinning, as on Android | — |
| `adb reverse` to a test hub | — | The simulator shares the Mac's loopback, and the run's SSH session forwards a port of it to the test hub (2.8) | — |
| Hardware keyboard chords | Available; the system keeps a few for itself (the Command and Globe combinations) | `Ctrl+]` / `Ctrl+[` as on every client; direct typing through key presses | Q17 |
| Share target for files | A share extension is a separate process with tight memory | The extension only lists panes and hands the file to the hub through the shared package; ten files and 8 MiB as on Android. The Duo simulator cannot debug most extensions (Xcode 27.1's notes [V]): tested on the plain iPhone simulator | — |
| Share links out | — | The system's share sheet | — |
| `muxway://open?pane=` | The same scheme. Universal links need a domain, and none belongs in a public repository | The custom scheme, validated as on Android | — |
| A hub on the local network | iOS asks the person before an app may reach the local network | The purpose string says why; a refusal reads as *no connection* with the reason | — |
| Free choice of where bars are | The bars are the system's | 2.2 | Q2, Q3 |

### 2.6 Architecture

```mermaid
flowchart LR
    subgraph P["Packages/MuxwayProtocol: Foundation only, builds on Linux"]
        A[Api, Json, Models, HubUrl, Setup]
        L[Lens, ClaudeLens, Board, Inbox, Feed, MailRows, Groups, Colours]
        T[Tiles, WindowLayout, Follow, Desk, Beside, AddMenu, Chords]
        I[Input, Keyboard, Ansi, Links, Names, Complete, Files, Shares]
        G[WatchGate, WatchMessages, Speech, Theme tokens]
    end
    subgraph S["Packages/MuxwayShared: Apple frameworks, no UI"]
        V[Vault: Keychain]
        ST[SettingsStore]
        N[Notifier: categories, actions]
        WC[WatchLink: WatchConnectivity]
    end
    subgraph APP["Muxway: the iPhone app, SwiftUI"]
        M[AppModel] --> UI[Sections: Panes, Inbox, Messages, Settings]
        UI --> PV[PaneView: strip, tiles, deck]
    end
    subgraph EXT["extensions"]
        SH[share extension]
        WI[widgets, Live Activity]
    end
    subgraph W["MuxwayWatch: the watch app, SwiftUI"]
        WB[board list, pane screen, reply]
        WW[complications, Smart Stack widget]
    end
    APP --> S --> P
    EXT --> S
    W --> P
    W -- "WatchConnectivity: asks, answers" --> WC
    P -- "HTTPS, Authorization: Bearer" --> H[(hub)]
    V --> K[(Keychain)]
```

- **`MuxwayProtocol`** is the Android `protocol` module in Swift: every
  rule that is not a pixel. It imports Foundation and nothing else (on
  Linux, Foundation's networking module), so it builds and tests with
  the open-source toolchain on Linux, against the real hub, agent and
  tmux, exactly as Android's JVM suite does. `Api` makes requests
  through a small transport protocol whose one implementation is
  `URLSession`: no redirects followed, no cookies, no cache on disk, a
  2 MiB cap on bodies. Linux's `URLSession` is another implementation
  than Apple's, so the same end-to-end suite also runs on macOS.
- **`MuxwayShared`** is what the app, the watch app and the extensions
  share and Linux cannot build: the Keychain vault, settings,
  notification categories, the watch link.
- **The app** has one model, as Android has: which section, the listing
  of every hub, one state per open pane, the calls into `Api`.
- **The watch app** holds no token: it sends requests to the iPhone app
  and draws the answers, and `WatchGate` in the package decides on the
  phone what may pass.

**Minimum OS: iOS 27.1 and watchOS 27.** The Duo APIs (`ArrangementView`,
`ReservedRegion`, the vertical bars' own modifiers) are iOS 27.1 [V].
One person will run this, on devices that ship with these systems; an
older minimum would put every Duo API behind an availability check and
double what must be tested, for nobody. An iPhone that is not a Duo and
runs iOS 27.1 gets the same app: compact width, the bars where they
always were, no reserved regions, one tile or tiles stacked or side by
side by the same rules. Q4.

**Dependencies: none from third parties** as planned. JSON is
Foundation's; the QR scanner and generator, PDF and Quick Look, speech
and audio are the system's. The monospace font for pane content is
bundled (DejaVu Sans Mono, as Android bundles it, with its licence in
`THIRD_PARTY.md`), since the system's monospace font does not line up
every box-drawing and block glyph [M]; the pixel font, if the look's
level asks for one, likewise. Build tools, pinned: the Swift toolchain
(6.4.x, in `.swift-version`), Xcode (27.1 or later), and XcodeGen if the
project is generated (Q13).

**The connect flow.**

```mermaid
sequenceDiagram
    participant O as Owner's terminal or admin page
    participant C as Camera / link
    participant A as App
    participant K as Keychain
    participant H as Hub
    O->>O: token create, drawn as a connect code
    C->>A: muxway://connect?hub=…&token=…
    A->>A: Setup.parse: only this scheme, strict percent-decoding
    A->>A: HubUrl.check: https, no user, query or fragment
    alt the hub is listed with a token
        A->>A: ask: replace it, or keep it
    end
    A->>K: store under the hub's id (this device only)
    A->>H: GET /v1/panes, Authorization: Bearer
    alt 200
        H-->>A: panes
        A->>A: Panes, the hub's section
    else 401
        A->>K: delete that hub's token
        A->>A: Settings → Hubs, saying which hub refused
    end
```

**A notification, as planned without push.**

```mermaid
sequenceDiagram
    participant P as muxway ask (in the pane)
    participant H as Hub
    participant A as App (open, or just left)
    participant N as Notification Centre
    participant W as Watch
    P->>H: question, choices [yes, no]
    A->>H: GET /v1/events?wait=30 (held)
    H-->>A: event with choices
    A->>H: GET /v1/panes
    A->>N: ? question · deploy, actions: Open, yes, no
    N-->>W: mirrored by the system while the phone is locked
    N->>A: action "yes" (device unlocked)
    A->>A: in the last listing, writable, offered?
    A->>H: POST /v1/panes/alice-laptop/work/1.0/answer {"choice":"yes"}
    H-->>A: 204
    A->>N: remove
```

**The same with push, if Q5 says so** (the dashed part is new in the
core):

```mermaid
sequenceDiagram
    participant H as Hub
    participant AP as Apple's push service
    participant X as Notification extension
    participant N as Notification Centre
    H-->>AP: push for the device: no pane, no text, only "look"
    AP-->>X: delivered, the app not running
    X->>H: GET /v1/inbox, Authorization: Bearer (token from the Keychain)
    H-->>X: what waits
    X->>N: ? question · deploy (text only with the setting)
```

**The watch.**

```mermaid
sequenceDiagram
    participant W as Watch app
    participant P as iPhone app (woken by the message)
    participant G as WatchGate
    participant H as Hub
    W->>P: board?
    P->>H: GET /v1/panes (every hub)
    P-->>W: board: rows ranked, live, computed at
    W->>P: pane/key {id, key of the row, Enter}
    P->>G: allowed? listed? writable? whitelisted? under the limit? seen before?
    G->>H: POST /v1/panes/…/input {"key":"Enter"}
    H-->>G: 204
    P-->>W: done {id, ok}
```

### 2.7 The look: retro, and by the guidelines

> **Decided by the owner, 2026-12-06: look D2, everywhere.** A throwaway
> prototype was built and shot on the iPhone Duo and iPhone simulators
> (iOS 27.2) in five looks: A, B and C below, and two more, D1 and D2,
> after the owner asked for C with the main bar retro as well. The owner
> picked D2 from the folded Duo's pane view and asked for everything to
> be made like it, the visuals to be tuned later. What follows in this
> section up to "Three levels" is the ground the choice was made on; the
> recommendation of B there is superseded, and so are 2.2's
> recommendation of a system tab bar and the rule "no custom bar".
>
> **What D2 is.** The system's tab bar and navigation bar are hidden and
> the app draws both: the section bar (*Panes*, *Inbox* with its count
> as `[2]`, *Mail*, *Set*) and the pane view's actions (back, park,
> switch, keys, more) as square cells in the theme's ink, the selected
> one inverted. The bars stand where the system would have stood its
> own: they follow `toolbarVerticalEdge`, so they are one column at the
> trailing side on the folded Duo and a row at the bottom on an iPhone.
> Sheets, menus, alerts, the keyboard and the status bar stay the
> system's.
>
> **What the prototype showed.** The system tab bar stays a rounded
> glass capsule under every public setting tried. With it hidden the
> folded Duo still reserves the side column and still reports the edge.
> Without the system's title band the pane has about 620 pt of height
> on the folded Duo against 562 pt in D1.
>
> **Themes.** The family's three, as a setting: amber (default), green,
> paper, with the core guideline's values. This replaces "paper is the
> light appearance" below. Whether *Automatic* (paper by day) is offered
> beside the three is tuned later.
>
> **Not yet seen, and checked in the phase that builds the bars:** the
> back swipe from the edge with the navigation bar hidden; any real
> unfolded or part-folded pose (the simulator's hinge moves only by
> hand in a GUI); the keyboard up, rotation, VoiceOver, Dynamic Type at
> accessibility sizes. If the back swipe cannot be kept, the pane
> view's actions alone go back to the system's toolbar (look D1) and
> the owner is told.

The rule (AGENTS.md section 4): **the system carries the structure,
retro is the theme.** Apple's branding page says the same from its side:
"Express your brand with familiar components … ensure that details like
sizing, placement, and behavior continue to preserve a familiar
experience", and "Even a highly stylized interface can be approachable if
it maintains familiar behaviors and patterns" [V].

**What each system component lets an app set.** The guidance is Apple's
[V]; the API named in the third column is the SDK's as known before
iOS 27 [M] unless marked, and each is confirmed by compiling in the
phase that first uses it.

| Component | Can be themed | With | Cannot, or should not |
|---|---|---|---|
| The whole app | the accent colour; a monospaced design for every system text; the colour scheme | the asset catalogue's accent colour, `tint`; `fontDesign(.monospaced)`; colour assets with light and dark variants | An appearance of the app's own, apart from the system's: "Avoid offering an app-specific appearance setting" [V]. Dark only is for "rare cases" [V] |
| Tab bar | the selected item's colour (the accent); badges; its symbols (custom symbols allowed) | `tint`, `badge`, `Label` | The Liquid Glass material, its shape and radius, where it stands. Colour on it "sparingly" [V]. A label font of its own: only through UIKit's appearance objects [M], and a pixel font there fails the minimum sizes |
| Toolbar, navigation bar | symbols and titles; one prominent action in the accent; the title's text | `Label`, `ToolbarItem`, custom symbols | A custom bar, a custom view as an item, a text-only item: none stands vertically on Duo [V]. Backgrounds and tinted controls: "Reduce the use of toolbar backgrounds and tinted controls" [V]. Corner radii: "concentric with bar corners" [V] |
| Sidebar | row content, symbols, fixed colours "sparingly" where they carry meaning [V] | row views, `listRowBackground` | The glass it floats on |
| Lists and forms | the list style; row, section and list backgrounds; separators' colour or none; fonts of the app's own row content; section headers as views | `listStyle`, `listRowBackground`, `scrollContentBackground`, `listRowSeparator`, `listSectionSeparator` | The edit mode's and swipe actions' own shapes |
| Sheets | everything inside; the sheet's background | `presentationBackground` | The corner radius is settable (`presentationCornerRadius`) and should stay the system's: on Duo sheets slide away from the fold and stop short of the camera, shaped by the system [T] |
| Menus, context menus, alerts, confirmation dialogs | titles, symbols, the destructive role | — | Font, shape, material: none is the app's |
| Buttons in the content | style, shape, border, tint, font: "highly customizable" [V] | `buttonStyle`, `buttonBorderShape`, an own `ButtonStyle` with a pressed state | Glass effects in the content layer: "Don't use Liquid Glass in the content layer" [V] |
| Text fields | font, tint (the caret), background, border; correction and smart punctuation off | text input modifiers | The system keyboard: only its light or dark appearance |
| The keyboard's accessory row | its buttons | toolbar items in the keyboard placement | Its bar |
| The app's own content (a pane, a tile, the strip, the deck) | everything: font, colours, corners, box drawing, glow and scanlines | drawing | Text that carries meaning under the minimum size (11 pt on iOS [V]); less than 4.5:1 [V]; blinking and motion with Reduce Motion on [V] |
| Text sizes | custom fonts scale with Dynamic Type when declared relative to a text style | `Font.custom(_:size:relativeTo:)` | "If you use a custom font, make sure it implements the same behaviors" (Dynamic Type, Bold Text) [V] |
| Status bar, Dynamic Island, the home indicator | — | — | Nothing |
| Notifications | title, text, the actions' titles | — | Their look |
| Watch complications, Smart Stack widget | text, symbols, a gauge; a background colour in the Smart Stack that "conveys meaning" [V] | WidgetKit | The face tints or inverts them: "Convey meaning without relying on specific colors" [V] |
| The watch app | the accent colour, fonts, backgrounds in content | as on the phone | No tab bar and no sidebar on watchOS [V] |

**Appearance.** The family has two phosphors and paper. They map onto
the system's own switch instead of beside it: **dark appearance is
phosphor** (amber or green, a setting, which is a choice of ink and not
of appearance), **light appearance is paper**. The app then follows
*Automatic* like every other. A setting *always phosphor* would be the
"rare case" Apple allows; it is not planned (Q1 names it under C).

**Contrast.** The family's tokens against Apple's 4.5:1: ink on
background passes in all three themes by a wide margin; *dim* is close to
the line in amber and green and *faint* is below it, so *faint* is for
rules and frames only, never text, and with Increase Contrast on *dim*
becomes the ink. A unit test computes every pair a theme uses for text.

**Three levels, for the owner to choose (Q1).**

| | A: tinted | B: retro content (recommended) | C: maximal |
|---|---|---|---|
| Bars, sheets, menus | the system's, untouched; accent in the theme's ink | as A; the family's glyphs enter the bars as **custom symbols** (`▦ ⊡ ⚑ ✉ ☾ ⇗`), each with a title | bar backgrounds made opaque and black; pixel font forced into titles and tab labels through UIKit appearance; text glyphs instead of symbols; sheets with square corners |
| Type | monospaced system font everywhere (it has Dynamic Type and Bold Text built in) | as A; section headers and the brand in the pixel font, scaled with Dynamic Type, never under the minimum, falling back to the monospaced font at accessibility sizes | pixel font for every heading and label |
| Lists, forms | system styles, system backgrounds | plain style on the theme's background; the theme's row backgrounds; rules drawn as the family draws them (`── alice-laptop ──`); the lens's glyph and word in rows; square buttons and frames **in the content** | every row a boxed terminal line; system row chrome suppressed |
| Pane content, tiles, strip, deck | retro, whole | retro, whole | retro, whole |
| Effects | inside a pane only | glow on the brand and headers too; scanlines inside panes only | scanlines and vignette over the whole window, bars included |
| Appearance | follows the system: paper light, phosphor dark | the same | dark only |
| Against the guidelines | nothing | nothing found: all of it is the content layer and the accent | toolbar backgrounds and tinted controls; concentric corners; text-only items do not stand vertically on Duo; an app-own appearance; glass covered |
| Risks | looks like a system app in amber: the family may not recognise it | the pixel font's legibility at small sizes (kept to headers, with the fallback); a plain black list under glass bars must keep its top rows readable (Apple: the resting state "maintains clear legibility" [V]); more to test under Dynamic Type and Increase Contrast | bars that do not move to the side on Duo, the very thing the owner asked to follow; Dynamic Type breaks in forced bar fonts; contrast and motion complaints; if ever listed, the likeliest level to meet a reviewer's objection |

**Recommended: B.** It is retro wherever the app owns the pixels and
Apple's wherever the system must be able to move, fold and resize
things. Anything of B that reads badly on the device falls back to A's
answer for that component alone. App Review: a build installed from the
owner's own Xcode or through TestFlight for the owner's own team is not
reviewed; the guidelines were not read for this plan [?] and are read
before any listing.

### 2.8 Build and test reality

**This development machine is Linux, with no `swift` and no
`xcodebuild`** (checked). **The owner's Mac is reachable from it over
SSH**, as the owner's other machines are. Its address, account and paths
are the owner's and appear in no tracked file: scripts take the SSH
destination from the environment (`MUXWAY_MAC`) and work in a clone
under that account's `~/sources`.

| Where | What can be built and tested | How |
|---|---|---|
| This Linux machine | `MuxwayProtocol` only: `swift build`, `swift test`, and its end-to-end suite against the hub, agent and tmux built from the core checkout (Go and tmux are here) | Not installed yet. The official `swift` container image pinned by digest to the Mac's own version, 6.4.2 (Docker is here), or `swiftly`, swift.org's per-user installer. Q15 |
| GitHub's Linux runners | The same, on every push and pull request, forks included: nothing of the owner's is in reach there | the `swift` container |
| The owner's Mac, by an agent over SSH | Everything else: `MuxwayShared`, the app, the watch app, the extensions, unsigned, for the simulator; `swift test` of the package on macOS; XCUITest on the iPhone, iPhone Duo and Apple Watch simulators; screenshots | `xcodebuild` and `xcrun simctl` in the clone; the run directory copied back here; recorded as a test run like the other clients' |
| Only the owner | An Apple Developer account, a team, bundle identifiers, signing, push keys, TestFlight; installing on the real Duo and the real Watch; downloading simulator runtimes and installing tools on the Mac; everything a simulator does not have: the hinge in the hand, reach, the outer display's real size, double tap, a complication on a real face, a headset, the Local Network prompt, battery | by hand; the test tables say which checks these are |

**The Mac as it is today**, and what is missing:

| | Found | Needed |
|---|---|---|
| macOS, Xcode, Swift | 27.2.1, Xcode 27.2, Swift 6.4.2 | enough: Xcode 27.1 is the first with the Duo SDK [V] |
| SDKs | iOS 27.2, watchOS 27.2 | enough to **build** |
| Simulator device types | iPhone Duo, iPhone 17 and 18, Apple Watch Series 11 | enough |
| Simulator runtimes | iOS 26.0 to 26.5, watchOS 26.0 to 26.5 only | **iOS 27.2 and watchOS 27.2 are not downloaded.** Until the owner fetches them (Xcode → Settings → Components) nothing can **run**: no Duo simulator, no UI test, no screenshot. Phases 0 and 1 do not need them; phase 2 does |
| Go, tmux | neither | not needed, see below |
| Homebrew, `gh`, gitleaks, XcodeGen | none | none needed on the Mac but XcodeGen, if Q13 says so |
| Disk | about 40 GiB free | two runtimes take a good part of that; old derived data is cleared by the run script |

**The hub stays on Linux.** A UI run needs a throwaway hub, agent and
tmux. They run here, where the core is built and tested anyway, and the
SSH session that starts the Mac's tests forwards a loopback port of the
Mac to the hub's loopback port here (`ssh -R`). The simulator shares the
Mac's loopback, so the app under test connects to `http://127.0.0.1:<port>`,
which `HubUrl` allows in a debug build, and reaches the test hub; the
Mac needs neither Go nor tmux, and nothing of a run's hub exists on it.
The forward lives as long as the run and binds loopback on both ends.

```mermaid
flowchart LR
    subgraph L[this Linux machine]
        E[scripts/e2e.sh] --> H[throwaway tmux, hub, agent on loopback]
        E --> PT[swift test: unit and e2e of the package]
        E --> S[ssh to the Mac, with -R port]
        RD[run directory: summary, results.xml, logs, screenshots, secret search]
    end
    subgraph M[the owner's Mac]
        S --> C[clone at the commit under test]
        C --> B[xcodebuild build-for-testing: app, watch, extensions, unsigned]
        B --> U[XCUITest on simulators: iPhone, iPhone Duo, Apple Watch]
        C --> MT[swift test of the package on macOS]
    end
    U -- "http://127.0.0.1:port, forwarded" --> H
    MT -- forwarded --> H
    U --> X[xcresult, screenshots, logs: copied back, paths scrubbed]
    X --> RD
    RD --> R[scripts/record-run.sh: the test-run issue]
```

Consequences that the plan does not hide:

- App and watch code written here is **not compiled** until it has been
  built on the Mac. With SSH that loop is a minute or two, not a CI
  queue; it still means a change is unbuilt until the run says
  otherwise, and a pull request says which of its parts were built, run
  or neither.
- The Mac is the owner's own, in use, with the owner logged in. A run
  boots simulators and takes its processor for minutes. Runs are started
  by the agent when a phase needs them, one at a time, never on a
  schedule; the clone under `~/sources` and the simulators the run
  creates (named `muxway-…`, deleted after it) are all it touches. It
  installs nothing, downloads nothing and changes no setting; what is
  missing is asked of the owner.
- Nobody on this side sees the app move. Screenshots per step come from
  the UI tests; how it feels is the owner's to say.
- Apple's notes for Xcode 27.1 list for the Duo simulator: a first
  launch of several minutes, no StandBy, and "Running and debugging most
  app extensions is unavailable" [V]. Extensions are tested on the plain
  iPhone simulator.
- No way to set the Duo simulator's pose from a script was found [?].
  If there is none, UI tests cover the two flat displays (the two size
  classes, which Apple calls "the fundamentals for every pose") if the
  simulator can at least be booted on either, the fold's layout is
  covered by unit tests of the layout function fed with synthetic
  regions (f3), and the folded poses are checked by hand on the device.
  Phase 2 begins by finding out and writes down what it found.
- **Privacy of a run.** Build logs and result bundles from the Mac carry
  its account's name and paths. The run directory is never committed
  (the family's rule); the script that copies it back replaces the home
  path and the host's names with placeholders, and the secret search and
  the deny-list run over the whole directory before `record-run.sh` may
  make an issue of its summary. Screenshots show the simulator and the
  throwaway hub only.

**Why not a GitHub Actions runner on that Mac:** this repository is
public and the Mac is personal; a self-hosted runner there would let a
workflow, and so in the worst case a pull request, run code on it and
print its names into public logs. Runs over SSH are started by the
owner's own agent and by nothing on GitHub. GitHub's hosted macOS
runners are an optional later addition for builds on every push; they
would need an image with Xcode 27.1 or later [?] and are not part of
this plan.

> **2026-12-07:** added after all, at the owner's word. The hosted
> `xcode-27` image carries Xcode 27.2 and the iOS 27.2 and watchOS 27.2
> simulator runtimes; `.github/workflows/mac.yml` runs
> `scripts/mac-tests.sh` there. Still no runner on the owner's Mac.

## 3. Protocol and API changes

**For parity: none.** The client speaks protocol v1 as it is, the calls
the Android client's `docs/ARCHITECTURE.md` lists, and sends the
device's model as its `client` label.

**What changes in the core because of this client.** Listed, not made;
each becomes an issue in the core after approval (Q20).

1. `AGENTS.md` section 4, in the core and in every client's copy: one
   sentence for the owner's decision of 2026-12-06: on Apple's platforms
   the system's components carry the structure and retro is applied as
   their theme; the wording of this repository's section 4.
2. `docs/ui-guideline.md`:
   - the repositories' paragraph names `muxway-ios`;
   - 1.5 *Look*: the same decision, the mapping of paper and phosphor
     onto the light and dark appearance, and the watch's rule about
     colour alone;
   - 1.6 *Actions and their triggers*: an **iOS** column, a cell per
     action (from the inventory above);
   - the Android-only table: the rows that are a phone's and not
     Android's (connect code, the hubs list, settings, swipe and pinch,
     watch and notifications, the watch's pane screen, the admin
     section's read side) say so, or move to a section for both phones;
   - a new **iOS only** section: the system tab bar and its badges, the
     split view on the inner display, the fold and the poses, bars at
     the side, the Smart Stack widget and complications in place of the
     face, the cover in place of the screenshot block, what follows
     panes in the background.
3. `docs/ARCHITECTURE.md` and the README of the core: the list of
   clients.
4. `docs/testing.md` of the core, if it lists the clients' suites.
5. **Only if Q5 chooses push**, a feature of its own with its own plan
   in the core:
   - `POST /v1/push/devices` and `DELETE /v1/push/devices/{id}`: a
     device token, bound to the bearer token that registered it and
     gone with it;
   - a sender in the hub: HTTP/2 to Apple with a signed provider token
     (the Go standard library has both), the key's path, its id, the
     team and the topic in the hub's configuration, never in a response
     or a log;
   - what a push carries: nothing of a pane, by this plan's
     recommendation;
   - a flag in `GET /v1/me` or `/v1/hosts` so a client knows the hub
     pushes; rate limits; a device Apple reports gone is forgotten;
   - the security analysis of a hub that now talks to a third party.
   A hub can only push to an app signed by the team whose key it holds:
   a self-hosted hub and a self-built app belong together, and the
   feature page says so.
6. Nothing else. The connect code, `muxway://open`, the transcriber's
   WAV and every endpoint are used as they are.

## 4. Security analysis

**What an attacker gains.** A token types into a shell. Everything
below is about who can get at the token, or make the app write.

- **The token.** A Keychain item per hub, accessible on this device
  only, never synchronised, never in preferences, a widget, a
  notification, a log, an error or a crash report. Shown never after
  saving. A refused token (`401`) is deleted and never retried, since
  each retry counts toward the hub's lockout. With Q11, optionally
  behind Face ID.
- **Transport.** `https` with the system's trust evaluation; `http`
  only to loopback and only in a debug build; no redirect is followed,
  so a proxy cannot carry the token elsewhere; `Authorization: Bearer`,
  never a URL parameter; no cookie store, no cache on disk, so pane
  content is in memory only.
- **Input out.** Text loses control characters but the newline and is
  capped at 4096 bytes; keys come from the protocol's list; the field
  has smart punctuation and correction off so what is sent is what was
  typed; a read-only pane has no line and no gesture that sends.
- **Input in.** Everything from a hub is hostile until parsed: bodies
  capped at 2 MiB, JSON read defensively, strings cleaned of control
  characters and capped, a question's choices checked against the
  protocol's limits, pane content reduced to text and SGR. A link opens
  only as `http` or `https` through the system; a file from a pane
  opens in Quick Look from the app's cache, never executed.
- **Links into the app.** `muxway://open` and `muxway://connect` can be
  fired by any app or web page. *open* names a pane that must fit the
  address grammar and be in the listing; it sets nothing else.
  *connect* is parsed strictly and never replaces a stored token
  without asking.
- **Writes that start outside the app**: a notification's action, the
  watch, a widget's button, a share. Each is checked against the last
  listing (listed, writable, the choice offered) before a request
  leaves; a notification's answer needs the device unlocked; the first
  action is *Open*, so a double tap or a slip answers nothing.
- **The watch** holds no token and reaches no network of its own. The
  iPhone's `WatchGate` checks every request: the owner's *watch may
  answer* (off by default), the address, the key whitelist, the rate
  limit, a repeated id. Messages are read defensively on both ends.
  Standing alone (Q7) would change this and is not planned.
- **What others can see.** The Lock Screen, a wrist, a complication,
  the Smart Stack and a Live Activity show kinds and pane names;
  *notification text* is off by default. The app is covered in the app
  switcher. Screenshots cannot be refused on iOS, and the feature page
  will say so.
- **Extensions** (share, widgets, a notification extension with push)
  reach the token through a shared Keychain group of the same team:
  each is a process that can read it, so each is as small as it can be
  and logs nothing.
- **Push, if chosen**, carries no pane's name or text: Apple's servers
  and a locked phone's database see only that something waits.
- **Logging.** Nothing of a token, a request, a pane's content, an
  address or a typed line, in any build's log.
- **Dependencies.** No third-party code is linked. Bundled fonts carry
  their licences.
- **The build.** No signing material in the repository or in a run's
  reach; no workflow of this public repository runs on the owner's
  Mac, whose builds are started over SSH by the owner's agent (2.8);
  the test hub's port is forwarded loopback to loopback for the length
  of a run; the repository holds placeholders where an Apple team or bundle
  identifier would be, the real ones in a file that is not committed
  (Q14).

Grants: nothing new. The client uses read and write grants as the hub
gives them and offers a control only where the listing says it may.

## 5. Privacy check

This plan, the scaffolding around it and its commit contain no real
host, address, domain, person, token, device identifier, Apple team or
bundle identifier: `hub.example.com`, `alice-laptop`, `alice`,
`com.example.muxway`. The owner's request is quoted without a name. The
deny-list was run over every tracked file and the commit. The risks this
client adds to the family's list are in AGENTS.md section 1: Apple
account identifiers, and the names and paths of the Mac that builds it,
which no tracked file, issue or log may carry.

## 6. Test plan

The suites, by where they run (2.8): **unit** and **e2e** are `swift
test` of `MuxwayProtocol`, on Linux and on the Mac; **UI** is XCUITest on
the Mac's simulators, against the hub on Linux through the forwarded
port; **hand** is the owner on the devices. Security first.

| # | Test | Kind | Expected |
|---|------|------|----------|
| s1 | No token, a wrong token, a revoked token on every call the client makes | e2e-security | `401`; the client deletes that hub's token, retries nothing |
| s2 | A read-only token: input, key, mouse, resize, answer, later, alias, mail, share, file, close, split, session | e2e-security | each refused by the hub; the client's model offered none of them |
| s3 | A token for one host asks for another's pane, inbox, desk, mail | e2e-security | not listed, `404` or `403`, nothing shown |
| s4 | `HubUrl`: `http` to a public name, a user in the URL, a query, a fragment, a redirect answered by the hub | unit, e2e-security | refused before any request; the redirect is not followed and the token is not sent on |
| s5 | Text with control characters, escape sequences, over 4096 bytes; a key outside the list; raw bytes as a key | unit, e2e-security | cleaned, capped or refused by the client; refused by the hub when sent anyway |
| s6 | Hostile hub (a server that misbehaves): oversized body, broken JSON, wrong types, a choice list beyond the limits, control characters in names, a pane id that changes under an address | unit | "the hub's answer made no sense", never a crash; no button drawn from a bad list; a stranger's screen never drawn in a tile |
| s7 | `Ansi`: every escape but SGR and OSC 8 links dropped; a link's scheme other than http(s) | unit | text only; no link |
| s8 | Connect code: another scheme, broken percent-escapes, invalid UTF-8, an `http` hub, a hub already listed | unit | rejected; asked before a token is replaced |
| s9 | `muxway://open` with an address outside the grammar, an unlisted pane, extra fields | unit, UI | nothing happens |
| s10 | `WatchGate`: setting off, unlisted pane, read-only pane, key outside the whitelist, eleven writes in a minute, a repeated id, an answer that was not offered | unit | each refused with its word; a repeat answers the same and writes once |
| s11 | A notification action for a pane that left the listing, became read-only, or whose question was answered elsewhere | unit, UI | no request; the notice says *nothing waits there any more* |
| s12 | Replay: the same answer or input request sent twice | e2e-security | the hub's own rule holds (`409 no_question` for an answer) and the client says so |
| s13 | Rate limits: inputs, resizes, clips and files faster than the hub allows | e2e-security | the hub's refusal in words; the client sends one request at a time |
| s14 | The secret search: every log of the run, the app's console log in the simulator, the run directory | e2e-security | the run's tokens and secrets appear nowhere |
| s15 | The Keychain item's attributes: this device only, not synchronised; nothing of a token in preferences or the app's container | UI (a test hook reads the attributes) | as planned |
| s16 | The run's privacy: the run directory after a Mac run, and the summary an issue would be made of, searched for the Mac's account, host names and home path and for the deny-list; no workflow file names a self-hosted runner or a pull request trigger with write access | check (in `scripts/e2e.sh`, before a run may be recorded) | nothing found; else the run is not recorded |
| s17 | Theme contrast: every text pair of amber, green and paper | unit | at least 4.5:1 |
| f1 | Each protocol feature of the Android client's table: list, read with `ETag`, type with `read=1`, keys, mouse with `count`, resize and window fits, split, session, close, alias, later, dir, events, answers, inbox, mail, talk, shares, transcribe, files, preview, git, desk, admin | e2e | as the core's protocol page says |
| f2 | The pure rules, with the Android suite's cases: `Lens`, `Board`, `Tiles`, `Follow`, `Desk`, `Beside`, `AddMenu`, `Groups`, `Feed`, `MailRows`, `Shares`, `Files`, `Links`, `Names`, `Complete`, `Keyboard`, `Chords`, `Colours` | unit | the same answers as the Kotlin ones |
| f3 | The tile layout with reserved regions: no fold, a fold along each axis, active and inactive, one to four tiles | unit | the root divider on an active fold; no header in the region; shares kept when it goes inactive |
| u1 | Connect by form and by link; the pane list of two hubs; a refused token | UI: `connect`, `list`, `refused` on the iPhone and both Duo displays | as drawn |
| u2 | Open a pane, type, send, a key, back; a second pane beside it; zoom | UI: `pane`, `typed`, `tiles`, `zoom` | as drawn |
| u3 | Closed to open and back with a pane open and a line half typed | UI on the Duo simulator, if poses can be scripted; else hand | the same tiles, focus and line |
| u4 | The inbox, a question's choices, later and wake; the tab's badge | UI: `inbox`, `answered`, `later` | as drawn |
| u5 | Dynamic Type at the largest size, Bold Text, Increase Contrast, Reduce Motion, VoiceOver labels on every control of the list and the pane view | UI: a screenshot each; an accessibility audit | nothing cut that carries meaning; no unlabeled control |
| u6 | The watch: the board from a fixture, a pane's tail, the reply menu; the problem states | UI on the watch simulator | as drawn |
| h1 | On the devices: every pose, the fold under tiles and under the deck, one-handed reach on the outer display, Split View beside another app, the Local Network prompt, a notification on the Lock Screen and the wrist, double tap, a complication on a face, the Smart Stack | hand | the owner's word |

UI tests take a screenshot per step into the run directory, from the
simulator and the throwaway hub only.

## 7. Documentation

With the phase that builds each: `docs/ARCHITECTURE.md` (packages,
targets, the protocol features used, as Android's); `docs/testing.md`
(the suites, the run directory, the Mac over SSH and its rules);
`docs/features/` with a page per feature, the same fifteen names as
Android's plus `duo.md` (the displays, the poses, the fold) and
`mac.md` (how a run reaches the Mac, what it needs there, what it never does there);
`THIRD_PARTY.md` for the fonts. In the core: section 3's list.

## 8. Implementation steps

Each phase is one pull request that can be merged and used on its own,
with its own short plan from the template where it decides something
this plan left open.

| Phase | What | Runs where | Done when |
|---|---|---|---|
| 0 | Scaffolding: `scripts/e2e.sh` (the suite's contract of the family: the hub here, the package's tests here and on the Mac, the UI run on the Mac through the forwarded port, one run directory), `record-run.sh`, the Linux workflow for pull requests, `docs/testing.md`, `mac.md`; an empty package that builds | Linux; the Mac over SSH | the empty package builds and tests in both places; a run directory comes back scrubbed (s16); the Linux workflow is green |
| 1 | `MuxwayProtocol`: `Api` and every pure rule, with the unit and end-to-end suites | Linux, and the Mac | s1–s14, f1, f2 pass against the core's `main` in both places |
| 2 | The app's shell: the project, the theme at the chosen level, the tab bar's sections, Settings → Hubs with the form, the scanner and the Keychain, the pane list | the Mac | u1; s15; the first screenshots of both Duo displays, sent to the owner |
| 3 | The pane view with one pane: the body, the size, the strip, the key row, the line, the command row, the swipe, the lens | the Mac | u2's first half; typing on the real Duo by hand |
| 4 | Tiles and the Duo layout: the split view on the inner display, the tree of splits, the fold, drag and drop, the add menu, zoom, close, new pane and session, the desk | the Mac; the device for the fold | u2, u3, f3; h1's poses |
| 5 | Attention: the inbox section and its badge, questions and answers, later and the minimised row, local notifications with their actions | the Mac; the device for the Lock Screen | u4, s11 |
| 6 | The watch: the app, the gate, the board on request, the pane screen and reply, complications, the Smart Stack widget | the Mac; the real watch | u6, s10; h1's watch checks |
| 7a | Talk: groups, mail and the messages section, share, pane names, the colour mark | the Mac | its page's tests |
| 7b | Files: attachments and the share extension, the file sheet, changes, links, the shell helper, copy a block | the Mac | its page's tests |
| 7c | Typing in full: completion, the ghost word, the keyboard board, the microphone, a hardware keyboard with direct typing | the Mac; a keyboard by hand | its page's tests |
| 7d | The rest: admin, help, the ear, status cards, what Android has gained meanwhile | the Mac | its page's tests |
| P | Push, if Q5 says so: the core's plan and change first, then the notification extension, the Live Activity | core; the Mac; the device (push does not reach a simulator the same way) | its own plan |

Phases 0 and 1 need nothing more on the Mac than it has. **Phase 2
waits for the iOS 27.2 simulator runtime, and phase 6 for watchOS
27.2**, which only the owner can download.

## 9. Questions for the owner

Each with the recommendation; an unanswered one is taken as recommended
only after the owner has said the plan is approved.

> **Approved by the owner, 2026-12-06**, in these words: "approve the
> plan as recommended. Build entire app in one PR". Every question
> below is answered as recommended, except Q1 and Q2, answered earlier
> the same day as look D2 (2.7). So: Q3 the strip in the content and
> the sidebar on the inner display; Q4 iOS 27.1 and watchOS 27, iPhone
> only; Q5 (a) now, push through Apple as a core plan of its own, not
> written here; Q7 the watch through the phone; Q9 *Open* first; Q10 the
> cover; Q11 later; Q12 as written; Q13 the project generated by
> XcodeGen, built from its pinned source inside the clone; Q14
> placeholders; Q15 all three; Q20 one issue each in the core.
> "One PR" replaces section 8's "each phase is one pull request": the
> phases are commits of one branch, in the same order.

1. **Answered 2026-12-06: D2** (app-drawn retro bars that follow the
   system's edge; themes amber, green and paper as a setting), see
   2.7. The question as it was asked: **How retro?** A (tinted system look), B (retro wherever the app owns
   the content: lists, headers, glyphs, frames; system bars and sheets
   untouched), C (maximal, against several guidelines). *Recommended: B*,
   with paper as the light appearance and phosphor as the dark one, and
   A's answer for any component of B that reads badly on the device.
2. **Answered 2026-12-06 with Q1:** the four sections, in the app's
   own bar, not the system's. As asked: **Sections as a system tab bar**: *Panes*, *Inbox* (badge: what
   waits), *Messages* (badge: not looked at), *Settings*? *Recommended:
   yes.* Alternatives: the adaptable sidebar; no tab bar, sheets as on
   Android.
3. **Where the panes' own tabs live.** *Recommended:* the sidebar is the
   strip on the inner display; in compact width a strip in the content
   above the tiles, and a title menu. Alternative: no strip at all, only
   the swipe and the title menu, which is as plain as iOS gets and loses
   the states at a glance.
4. **Minimum iOS 27.1 and watchOS 27**, iPhone only? *Recommended: yes.*
5. **Following panes while the app is closed.** (a) only while open or
   just left, with background refresh as a slow net; (b) push from the
   hub through Apple, as a core feature with its own plan, the push
   carrying nothing of a pane. *Recommended: ship phase 5 with (a) and
   say so in the app; decide (b) now so its core plan can be written
   alongside, because without it a question asked while the phone is in
   a pocket is not heard, which is most of what Android's client is
   for.*
6. **An Apple Developer Program membership** (paid)? Push needs it, as
   do TestFlight and builds that stay installed longer than a few days;
   without it the app is installed from Xcode on the Mac and re-signed
   every week. *Recommended: yes if Q5 is (b); otherwise the owner's
   call.* Signing is done by the owner at the Mac, in Xcode, with
   the owner's own account; an agent over SSH builds unsigned for the
   simulator and never signs.
7. **The watch: through the phone, holding no token** (as on Wear OS),
   or standing alone with a read-only token of its own? *Recommended:
   through the phone.* Standing alone can be asked again once the watch
   is in use.
8. **No watch face on watchOS**: complications on any face and the
   Smart Stack widget instead. *Recommended: accept; nothing else is
   possible.*
9. **Notification actions and double tap.** *Recommended:* the first
   action is *Open*, the question's choices follow and need the device
   unlocked; on the watch's pane screen double tap opens the reply menu
   and sends nothing. The other way (the first choice first) answers
   faster and lets a twitch of two fingers say *yes* to a deploy.
10. **In place of block screenshots:** a cover in the app switcher and
    panes hidden while the screen is recorded or mirrored, the setting
    off by default as on Android. *Recommended: yes*, and the page says
    a screenshot itself cannot be refused.
11. **The token behind Face ID?** An optional setting that asks for
    Face ID when the app opens after a while. *Recommended: later, as a
    setting off by default; not in the first phases.* With push, the
    Keychain item must be readable after the first unlock since boot
    rather than only while unlocked, so the extension can fetch: a
    small widening that Q5 (b) brings with it.
12. **Speech.** On the watch, the system's dictation in *type…* instead
    of a clip to the hub's transcriber; on the phone the hub's
    transcriber as on Android; the ear as the system's own announcing
    of notifications once there is push, and nothing of its own before.
    *Recommended: as written.*
13. **The Xcode project: generated from a text file (XcodeGen, pinned)
    or made by hand in Xcode on the Mac and committed?** *Recommended:
    generated*: it can be written and reviewed from this machine, and a
    project file is hard to read in a diff. The Mac has no XcodeGen and
    no Homebrew: the owner would install it once, or allow it to be
    built from its pinned source inside the clone with the Mac's own
    Swift. If neither is wanted, the owner creates the project in Xcode
    once and it is committed and edited as text from then on.
14. **Bundle identifier and team** stay out of the repository: the
    repository carries `com.example.muxway` and reads the real values
    from a configuration file that is not committed, which the owner
    writes once on the Mac. *Recommended: yes.*
15. **The Mac, and Swift on this machine.** (a) Download the iOS 27.2
    and watchOS 27.2 simulator runtimes on the Mac: without them
    nothing runs there, and phase 2 cannot start. (b) Confirm the
    arrangement of 2.8: an agent builds and tests over SSH in a clone
    under `~/sources`, one run at a time, creating and deleting its own
    simulators, installing and changing nothing. (c) On this Linux
    machine, the Swift toolchain as the official container image,
    pinned to 6.4.2. *Recommended: all three.* GitHub's hosted macOS
    runners can be added later for a build on every push; no runner is
    ever put on the Mac.
    *Done on 2026-12-07 at the owner's word:* GitHub's hosted macOS
    runner (the `xcode-27` image, Xcode 27.2) builds the app and runs
    the simulator tests on every pull request
    (`.github/workflows/mac.yml`); see `docs/testing.md`.
16. **iPad and Mac**: out of scope; the layout adapts by size class, so
    they are cheap to add later. *Recommended: leave out.*
17. **The hardware keyboard setting** is dropped (iOS hides its keyboard
    by itself); direct typing and the two pane chords are kept.
    *Recommended: yes.*
18. **Distribution**: from Xcode, or TestFlight for the owner's own
    team; no App Store listing. *Recommended: yes, and App Review is
    read only if that changes.*
19. **What Android does not have yet.** Where the core's guideline has
    decided a feature Android still lacks (the open parity issues),
    build iOS to the guideline when the surface arrives; where its issue
    still has an open question, wait for the answer. *Recommended: yes.*
20. **The core's changes** (section 3) as one issue each in the core
    after approval, the guideline's iOS column written with phase 2 and
    filled as phases land. *Recommended: yes.*

---

## Review (after implementation)

Written 2026-12-07, after the one pull request the owner asked for.

- [x] Diff matches the plan, deviations explained here
- [x] Security rules (AGENTS.md section 2) hold
- [x] Privacy check passed: `scripts/prepush-check.sh` clean and diff read
- [x] Docs and diagrams updated

### What was built, by phase

| Phase | Built | Not built |
|---|---|---|
| 0 | `scripts/e2e.sh`, `mac-run.sh`, `mac-tests.sh`, `mac-shots.sh`, `test-hub.sh`, `check-run.py`, `record-run.sh`, the Linux workflow, `docs/testing.md`, `mac.md` | |
| 1 | `MuxwayProtocol`: every file of the Android client's `protocol` module in Swift with its tests one for one, `Api` over a `Transport`, the end-to-end class (71 tests) | |
| 2 | the project (XcodeGen), the three themes, the app-drawn bars (D2), Settings with the hubs, the form, the scanner and the Keychain, the pane list | |
| 3 | the pane view with one pane: body in colour, the size, the strip, the key row, the line, the command row, the swipe, the lens, pinch | Claude Code's reshaping on the phone; the wheel where the program has the mouse |
| 4 | tiles (up to four, presets, shares dragged, zoom), the split view on the inner display, the fold in the layout, the add menu, close, new pane and session, the desk (read, open, write) | dragging a header or a tab to swap, split or lay across; following a desk that changes under an open view |
| 5 | the inbox and its count, answers, later and the parked chips, local notifications with *Open* first and the choices after | a Live Activity (it needs push) |
| 6 | the watch app (board, pane, reply menu), the gate on the phone, the board on request and as application context, complications in four families, the Smart Stack widget | the microphone clip (dictation is the plan's answer) |
| 7a | groups in the list and the strip, the mail sheet, the *Mail* section, share, pane names, the colour mark | |
| 7b | | attachments and the share extension, the file sheet, changes, the shell helper's links, copy a block (their rules are ported and tested; no screen calls them) |
| 7c | the two pane chords on a hardware keyboard | completion and the ghost word, the keyboard board, the microphone, direct typing on a hardware keyboard |
| 7d | admin, help | the ear (by the plan), status cards |
| P | | push: a plan of its own in the core, not written (core issue for the proposal) |

### Deviations

1. **The model is a library, not part of the app target.** `AppModel` lives
   in `MuxwayClient` beside `MuxwayProtocol` and imports Foundation and
   Observation only, so it is built and tested on Linux against a
   synthetic hub (`FixtureHub`) behind the same `Transport` a real hub is
   reached by. The plan's 2.6 drew it inside the app. Reason: the Mac was
   out of reach for most of the work, and this way most of the app's
   behaviour has tests that run without one.
2. **`MuxwayShared` holds the Keychain vault only.** Settings and the
   notification plan are pure and went into `MuxwayClient`; the watch
   link's two ends are in their apps.
3. **Dim text is lifted.** The guideline's `dim` is under 4.5:1 as text on
   amber's background and paper's panel; text takes `#a87100` and
   `#566656`. Reported to the core.
4. **Fonts.** Chrome is the system's Menlo (it has a bold), pane content
   the bundled DejaVu Sans Mono; headings are a pixel face drawn in code,
   as the prototype's were, so no pixel font file is bundled.
5. **The back swipe needed a delegate.** With the navigation bar hidden
   UIKit switches the pop gesture off; `BackSwipe` gives it back. The
   fallback to look D1 for the pane view's bar was not needed.
6. **In regular width the bar is the pane's**, and the list's own actions
   are a row at its top. The plan did not say whose the one bar is when
   list and pane stand side by side.
7. **The watch's *phone* entry is a message**, which opens the pane in the
   iPhone app, not Handoff.
8. **`scripts/swift.sh`** is the one way to run Swift here: the Mac's own
   toolchain, or the pinned container. On macOS this toolchain's
   `--xunit-output` leaves XCTest out, so the Mac's package results are
   read from the log.
9. **Section 8 said one pull request per phase**; the owner asked for one
   for the whole app.
10. **In regular width the list and the pane view are a row of the app's
    own, not the system's split view. This needs the owner's eye.** On
    the open iPhone Duo upright (a regular window 669 pt wide)
    `NavigationSplitView` laid its sidebar over a full-width detail:
    the first tile sat under the list, and after a turn the list was
    hidden with nothing to bring it back. Since `a557dca` the sidebar
    is put away (`.detailOnly`) and the detail column holds the list
    and the pane view side by side; part-folded with an upright active
    fold the list ends at the fold. Compact width is unchanged. It
    replaces a placement of the system's with the app's own, which
    AGENTS.md section 4 does not provide for; that section was not
    edited for it.
11. **In a tile too narrow for a question and its answers, the answers
    come first and the text after** (`cbd5bdf`): otherwise the first
    answer was cut and could not be pressed. Elsewhere the order is as
    before. Whether that agrees with the core's `docs/ui-guideline.md`
    is the owner's call.

**After the owner's first run on a real iPhone Duo (2026-12-07).** Three
faults, each with the change and the choices made for it; 12 is the
owner's decision, its details are this client's and wait for the
owner's eye.

12. **Full screen in regular width (an addition).** The owner: "When I
    do Split, I would expect left pane list to go away … There should be
    a 'fullscreen' button to go in and out." The core's
    `docs/ui-guideline.md` has nothing on it (the web and Android have no
    list beside the pane view), so every detail below is this client's:
    - a split (two or more tiles, or one zoomed out of them) puts the
      list away and the tiles take the width; a single pane opens with the
      list beside it;
    - the toggle is the first cell of the app's bar, `↔` *Full screen*, a
      switch (inverted while on, spoken on or off), in the top row in
      portrait and the side column in landscape; in regular width the bar
      shows four actions before `..`, not three, so it displaces none;
    - a single pane has the toggle too;
    - in full screen the back cell `<` and the swipe from the leading edge
      bring the list in (*back to the list*, as in compact width); with
      the list in there is no back cell;
    - the strip is back at the top of the pane view in full screen;
    - the choice lasts while the view stays a split or stays one tile, and
      is not saved: going from one to the other, or closing the last
      tile, hands it back to the rule, and a new split always puts the
      list away;
    - compact width has no toggle;
    - no hardware key: a key needs its row in the guideline first. The
      guideline has no row for this iOS-only action yet; adding one is
      the core's change, not made here.
    Part-folded with the fold upright, the tiles now span the fold, which
    the tile layout handles (the root divider on the fold,
    `docs/features/duo.md`).
13. **Nothing under a corner (a fix).** The app laid its title, the
    list's last rows and the side column's last cells by the safe area
    alone, which on the inner display in landscape is nothing at the top
    and the leading side, so the title's first letter and the list's
    last rows lay under the rounded corners, and the list scrolled its
    rows on under the home indicator. The bars now take the safe area
    with the corners adapted (`UIView.LayoutRegion.safeArea(cornerAdaptation:)`,
    read from the window by `EdgeProbe`): a row along the top or bottom
    edge keeps clear of the corners at its ends, the side column's last
    cell ends above the bottom corner, and with the bars at the side the
    content ends a little above the bottom's safe area. The background
    stays edge to edge. Nothing is placed by device name or pose.
14. **The input line is a box (a fix).** It was a bare `>` before a text
    view with nothing around it; the owner did not see where to press.
    It is now a box in the theme's ink with the prompt inside, a block
    cursor and a dim `type here` while empty, a three-point caret, and
    the whole box takes the keyboard, 44 pt at least.

### What is unverified

Rewritten 2026-12-07, after the hinge was found.

**The gate and the Mac (the owner's rule of 2026-12-07).** GitHub's
hosted runners are the gate on every pull request: the Linux suite,
and on hosted macOS the build, the packages' tests, iPhone 18 Pro and
the folded iPhone Duo. A test round (`scripts/e2e.sh`) always includes
the owner's Mac when it is reachable, with the open and part-folded
Duo, and no approval per run; when it is not reachable (or has no
Xcode 27.3) the round fails nothing and asks nobody: it prints a
warning naming what was skipped, writes it into the summary, and
carries on.

**iPhone Duo open, the main way this app is meant to be used, was
reached and tested on the owner's Mac on 2026-12-07.** A UI test sets
the hinge with `XCUIDevice.shared.hinge?.angle` where the Xcode 27.3
beta SDK and an iOS 27.3 runtime are (the owner's Mac; not GitHub's
image, which has Xcode 27.2, so no check on a pull request covers a
pose). The last round passed in the open pose and failed one test
part-folded; the numbers are under *Test run*, and
`docs/features/duo.md` has the faults the first pose run showed and
what became of each (the sliver was the split view, deviation 10; the
cut answers, deviation 11; the upside-down captures; the soft wrap,
a fixture's).

Closed: `testTwoTilesAgainstTheThrowawayHub` failed part-folded and
upright because the seated layout had a deck of its own, thrown away
with the line being typed into when the keyboard came up; one deck now
(`docs/features/duo.md`).

Not verified: the tiles' own root divider on an **active** division,
which no pose puts inside the tiles' view as the app is laid out
(`docs/features/duo.md`); a real device; a paired real watch; a
notification on a Lock Screen; signing.

Then everything else that needs the owner's hardware or account: Split
View, one-handed reach, the camera's scanner, the background refresh's
timing, the Local Network prompt, double tap, a complication on a real
face, the Smart Stack, VoiceOver by ear. On the simulator the watch app
was launched from its own fixture only: no simulator pair carried a
message between the two apps.

## Test run

The feature's full run, `scripts/e2e.sh` with the Mac half (the owner's
Mac), on 2026-12-07 at `f76544e`: **901 tests, 0 failed, 73 skipped**.

| Where | Tests | Failed | Skipped |
|---|---|---|---|
| Linux, the pinned Swift container: unit, model, and the 71 end-to-end tests against a hub built from the core's `main` | 433 | 0 | 1 |
| macOS (Xcode 27.2): the packages | 433 | 0 | 72 |
| iPhone 18 Pro simulator: the app's unit tests and the UI tests | 18 | 0 | 0 |
| iPhone Duo simulator, folded: the UI tests | 15 | 0 | 0 |
| The run's own checks: no secret of the run and nothing of the Mac in any file of it (s14, s16) | 2 | 0 | 0 |

The UI test that reads and types into a real pane ran on both
simulators against the run's throwaway hub, through the forwarded
loopback port. The skipped ones are the end-to-end class on macOS (it
runs on Linux) and one test that needs a script this repository does
not carry.

Of the plan's test table: s1 to s17, f1, f2 and f3 are covered by the
package's tests; u1, u2, u4 and u5 by the UI tests on the iPhone and
the folded Duo; u3 (closed to open and back) passed once, in the
`duo-open` configuration of the round on the owner's Mac below, and is
not in the pull request's gate; **u6 (the watch) is not covered**, and h1 is the owner's.

**The last round on the owner's Mac** (by `scripts/e2e.sh`, run
`20261207-203218`, 2026-12-07, at `616aff6`; the poses with Xcode 27.3
beta): passed, 983 tests, 0 failed, 98 skipped, the run's two checks
among them, in 26 minutes. The round at `97e08c9` (`20261207-172342`)
was the same with the iPhone and the folded Duo on iOS 27.3 as well
(25/0/8 each; 1036 tests, 38 minutes); that pair is no longer part of a
round. The run `20261207-164226`, at `fd741b3`, the first of
`scripts/e2e.sh` with the Mac answering, had every test green and
failed on its own two checks: the simulator's system log, kept there
as a trial, held the run's throwaway token and a home path; it is no
longer kept in a run that has a hub.

| Where | Tests | Failed | Skipped |
|---|---|---|---|
| Linux: the packages, end to end | 439 | 0 | 1 |
| macOS: the packages | 439 | 0 | 72 |
| iPhone 18 Pro, iOS 27.2 | 25 | 0 | 8 |
| iPhone Duo folded, iOS 27.2 | 25 | 0 | 8 |
| iPhone Duo open (`duo-open`) | 25 | 0 | 4 |
| iPhone Duo part-folded (`duo-half`) | 25 | 0 | 5 |

Open: part-folded, the app now and then does not come to rest for
XCUITest (60 s lost each time, no test failed; `docs/features/duo.md`).

**After the owner's first run on a device** (review items 12 to 14),
the round by `scripts/e2e.sh` with the owner's Mac, run
`20261208-002404`, 2026-12-08, at `3c6ef4d`: **passed**, 998 tests, 0
failed, 97 skipped, in 54 minutes; the secret, privacy and
`Config/Local.xcconfig` checks (s14, s16, s17) clean.

| Where | Tests | Failed | Skipped |
|---|---|---|---|
| Linux: the packages, end to end | 440 | 0 | 1 |
| macOS: the packages | 440 | 0 | 72 |
| iPhone 18 Pro, iOS 27.2 | 31 | 0 | 8 |
| iPhone Duo folded, iOS 27.2 | 28 | 0 | 8 |
| iPhone Duo open (`duo-open`) | 28 | 0 | 4 |
| iPhone Duo part-folded (`duo-half`) | 28 | 0 | 4 |
| The run's checks | 3 | 0 | 0 |

The edge test ran both ways up on the iPhone and the open and
part-folded Duo; the folded Duo's outer display took portrait only.
The rounds before it found, and the fixes answer: the list's rows
scrolling under the home indicator on the open Duo, the side column's
first cell 1.5 pt into the status area on the folded Duo, the top row
overflowing on the iPhone in portrait (the title now gives way), an
answer's target 2 pt over the body in a wide tile, and the owner's team
in two build logs (manual signing and the placeholder team since).

The skips are by design (pose tests outside a pose, the hinge proof,
the two back tests in regular width, u3 outside `duo-open`, the
fold-coordinates test where no division is reported). The packages on
macOS are two bundles, 405 and 34: the round before (`r7-full`, at the
tree of `cbd5bdf`) was written here as 405, one bundle's line; it was
439 then too, and had one failure part-folded, since fixed (above).
The first pose run (`pose1`, at `d6c3ed5`) had one failure in each
pose, `testOpenTheBarsStandWhereTheSystemStandsItsOwn`, which was the
split view hiding the list after a turn.

**The hosted macOS runner** (GitHub's `xcode-27` image, Xcode 27.2, the
gate on the pull request). As read on 2026-12-07 at `5c41696`, with the
simulators warmed first: **failed**, 484 tests, 2 failed, 90 skipped.

| Where | Tests | Failed | Skipped |
|---|---|---|---|
| macOS: the packages | 433 | 0 | 72 |
| iPhone 18 Pro simulator | 26 | 1 | 9 |
| iPhone Duo simulator, folded | 23 | 1 | 9 |
| The run's own checks | 2 | 0 | 0 |

The two failures were not the same test as in the run before (four on
the folded Duo then), and both were "Timed out while evaluating UI
query": `testTheInboxAnswersAQuestionAndParksAPane` on the iPhone and
`testTheLargestTextSizeCutsNothingThatCarriesMeaning` on the Duo. The
app's log of that run says where the time went: the tests looked every
element up with `firstMatch`, which walks the app's tree an element and
an attribute at a time through the app's main thread (median 0.3 s a
query, a tenth of them over 2 s, the worst 62 s), while the queries
XCUITest answers from one snapshot of the same tree took 0.12 s
(median) and under a second at worst. The commit after `5c41696`
resolves every element from a snapshot instead. No test was removed,
skipped or retried.

At `a40558d`, with that change: **failed**, 488 tests, 1 failed, 90
skipped (the packages 435/0/72; iPhone 18 Pro 27/0/9; folded Duo
24/1/9; 2 checks). No query timed out in its 39 UI tests. The one
failure was `testConnectingByTheForm` on the folded Duo, at the test's
`app.launch()`: "Application 'com.example.muxway' does not have a
process ID". The app's log shows the system started the app 38 s after
the launch was asked for and it then ran; the test runner never took
it up and gave up after 206 s. That is the simulator's launch on the
hosted runner, its cause is not known (the run keeps the app's log,
not the simulator's system log), and nothing was changed or retried
for it. **The pull request's text carries the hosted result of later
commits, since this file cannot name a run of the commit it is part
of.**

At `d9121eb`: **failed**, 494 tests, 1 failed, 92 skipped;
`testTheListAndThePaneViewPassTheAccessibilityAudit` on the folded Duo,
"Failed to terminate com.example.muxway" after 70 s at `app.launch()`.
What is established about these failures between two tests, and what
is not:

- The app was not busy. Its own log has it answering the test runner's
  queries on its main thread in under 0.1 s up to 3 s before the
  terminate was asked for, and nothing after.
- The model's one-second `tick` is not the cause. On the owner's Mac an
  idle app on a folded Duo simulator used 0.07 s of processor time in
  20 s on the list and on two tiles (0.14 s at the largest text size),
  `simctl terminate` took 0.3 to 1.9 s, and in a whole round the time
  from a test's terminate to its next session was 1.28 s (median) on
  the iPhone and the Duo alike. On the hosted runner the folded Duo's
  median (2.3 s) is no worse than the iPhone's (4.0 s).
- The cause is not known. From the commit after `d9121eb` the hosted
  job keeps what the simulator's system (SpringBoard, runningboardd,
  testmanagerd) said about the app (`MUXWAY_SYSLOG=1`,
  `logs/system-<simulator>.log`), so the next such failure says what
  the terminate ran into. Nothing was retried, skipped or removed.

At `97e08c9` both checks were green (`mac`: 494 tests, 0 failed, 92
skipped, 52 minutes), and at the next commit, `45dc0a1`, which changed
two documents and nothing else, `mac` failed again: 494 tests, 1
failed, `testTheInboxAnswersAQuestionAndParksAPane` on the folded Duo,
"Failed to get matching snapshots: Timed out while evaluating UI
query" at its first wait after the launch. So the hosted folded Duo is
not steady, whatever the commit. That run kept the system log: the app
answered the runner's first snapshot in 3.9 s and its main thread
"responded in time" 20 s later, and the simulator's system reported no
jetsam, watchdog or termination in those seconds. Where the other 50 s
went is not established; it is not in the app. From the commit after
`45dc0a1` the two simulators run as two jobs on two runners, which was
done for the time it takes, not as a cure.

At `616aff6`, as two jobs: `mac (iphone)` passed in 23 minutes (469
tests with the packages, 0 failed, 82 skipped) and `mac (duo)` passed
in 30 (27 tests, 0 failed, 10 skipped), side by side, against 52
minutes as one job.

Runs on `main` are recorded as `test-run` issues by the workflow; this
run is recorded with `scripts/record-run.sh` once the pull request's
checks are green.
