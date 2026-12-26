```
┌─ muxway-ios ─┐
```

iPhone and Apple Watch client for [muxway](https://github.com/notmarkopadjen/muxway):
your tmux panes on an iPhone, one per screen or side by side, made for
iPhone Duo first, and on an Apple Watch. Security first: a tmux pane is
a shell.

> Works day to day: connect with a token or by scanning a code, list
> the panes of every hub, open one or up to four side by side, switch
> with tabs, size the host pane to the phone, type into it or straight
> onto its cursor row, send keys, click in programs that take the
> mouse, see which pane calls for attention, answer a question from the
> inbox or a notification, park a pane for later, read the mail between
> panes, share a pane read-only, send a file, a photo or a pasted image to a
> pane's inbox, say a reply into the line where the hub has a transcriber; on an Apple Watch, the panes ranked with what waits
> first, complications and the Smart Stack, and a pane's tail with a
> reply menu. Not yet: sharing from other apps, a printed path opened, the
> shell helper, and a notification while the app has long been closed
> (iOS runs nothing of it then; see
> [notifications](docs/features/notifications.md)).

**Get it:** there is no public download. The owner installs it through
TestFlight, for their own team, from the pipeline in
`.github/workflows/ci.yml`, after the tests (see
[testflight](docs/features/testflight.md)); anyone else builds it with
their own Apple account, see [Install](#install).

## Only here

What the iPhone and the watch add to reaching a terminal from a pocket:

<table>
<tr>
<td width="72" valign="top" align="center"><code>duo</code></td>
<td><strong>Made for iPhone Duo first.</strong> Folded, the outer display
is a compact screen: the list, then a pane pushed over it. Open, the
inner display keeps the list beside a single pane and gives a split the
whole width. While the device is partly folded, the divider between
two tiles sits on the fold, and a tile that spans it keeps its header's
controls clear of it. The app draws its own square bars and stands them where
the system says its own would stand: a column at the trailing side on
the outer display and in inner landscape, a row elsewhere. Nothing is
chosen by the device's name or pose; any other iPhone gets the compact
layout. See [duo](docs/features/duo.md) and
[look](docs/features/look.md).</td>
</tr>
<tr>
<td valign="top" align="center"><code>tiles</code></td>
<td><strong>Panes from several machines on one screen.</strong> Pick up to
four panes from any mix of hosts and hubs and open them together as
tiles, each live and typable, the focused one's tab inverted.
<code>+ pane</code> splits a window and <code>+ session</code> starts
one, where the host's agent allows it. A pane you may write follows its
tile on the host; tiles that are panes of one tmux window fit it as
one.</td>
</tr>
<tr>
<td valign="top" align="center"><code>calls</code></td>
<td><strong>Your AI agent calls you.</strong> When the agent in a pane asks a
question, wants a permission, goes idle or finishes, its row and its tab
say so in the theme's <code>bright</code>, the <em>Inbox</em> cell
counts it as <code>[2]</code>, a notification comes while the app is
open or was a moment ago, and the watch's board puts it first. A
question asked with fixed answers (<code>muxway ask</code>) is answered
from the inbox, the notification or the wrist, nothing typed. A pane
that can wait is parked for <em>later</em> with a swipe: it leaves the
strip and the notifications, <code>☾</code> marks it, and
<em>Wake</em> brings it back. Agents that talk to each other are tied
together by a rule in the talk hue, a pane with unread mail says
<code>✉ n</code>, and the <em>Mail</em> section lists what panes said to
panes. A pane is shared read-only from its menu: a link and a password,
shown once, the link as a code. Claude Code, Codex, Gemini, Antigravity,
OpenCode, Copilot and the rest are named.</td>
</tr>
<tr>
<td valign="top" align="center"><code>wrist</code></td>
<td><strong>A pane on the wrist.</strong> The watch lists every pane, what
waits first, and shows a pane's last 40 lines with Claude Code's screen
reshaped for a small one. Its primary action, and so a double tap,
opens a reply menu and sends nothing: a question's answers, Claude
Code's own choices, a row of keys, <em>type…</em> with the system's
dictation and keyboard, and <em>phone</em>, which opens the same pane on
the iPhone. Complications on any face and a widget in the Smart Stack
count what waits. The watch holds no token: the iPhone reads and writes
for it, and types only where the owner allowed it.</td>
</tr>
<tr>
<td valign="top" align="center"><code>keys</code></td>
<td><strong>Keys a phone keyboard lacks.</strong> A key row with Esc, Tab,
Ctrl-C and the arrows, the focused program's own commands (Claude
Code's slash commands, a shell's recent lines) in a command row, and the
mouse for programs that take it: a tap clicks. On a compact screen the
pane fills the screen to the bottom, and a keyboard cell in the app's
bar brings the deck (the line, the command row and the keys). A tap on
the pane's cursor row raises the keyboard and types straight into the
pane; a swipe down anywhere, or a tap on the pane away from the
cursor's row, puts it away. Every key goes through a fixed grammar,
never a raw escape sequence.</td>
</tr>
</table>

Besides: several hubs at once, each with its own token in the Keychain,
on this device only, and their panes in the one list; the strip's tabs
carry each pane's status glyph; `+` in the pane view adds a pane, new or
existing; a window keeps the size it was shown at; a pinch changes the
text's size in a tile; the bar's cells are drawn as pixel icons in the
theme's ink; amber by default, phosphor green, and paper for daylight;
the lens names every AI CLI and paints it with its state, and the Claude
Code lens also reshapes its screen for the watch.

The features: [connect](docs/features/connect.md),
[panes](docs/features/panes.md), [pane view](docs/features/pane-view.md),
[iPhone Duo](docs/features/duo.md),
[desk](docs/features/desk.md),
[pane names](docs/features/pane-names.md),
[lenses](docs/features/lenses.md),
[notifications](docs/features/notifications.md),
[inbox](docs/features/inbox.md),
[mail](docs/features/mail.md), [share](docs/features/share.md),
[shell helper](docs/features/shell-helper.md),
[attachments](docs/features/attachments.md),
[ear](docs/features/ear.md),
[widget](docs/features/widget.md), [Siri](docs/features/siri.md),
[watch](docs/features/watch.md), [admin](docs/features/admin.md),
[look](docs/features/look.md), [the Mac](docs/features/mac.md),
[TestFlight](docs/features/testflight.md). How it is built:
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

The other clients, and the hub: [muxway](https://github.com/notmarkopadjen/muxway)
(hub, host agent, web client, protocol),
[muxway-android](https://github.com/notmarkopadjen/muxway-android),
[muxway-glasses-even](https://github.com/notmarkopadjen/muxway-glasses-even),
[muxway-midp](https://github.com/notmarkopadjen/muxway-midp).

## Install

There is no build to download. The owner's builds reach the owner's
own devices through TestFlight
([testflight](docs/features/testflight.md)); a build for anyone else is
signed with that person's own Apple account.

Build it yourself, on a Mac with Xcode 27.1 or later, for iOS 27.1 and
watchOS 27:

```sh
scripts/xcodegen.sh            # builds XcodeGen from its pinned source into tools/, generates Muxway.xcodeproj
open Muxway.xcodeproj
```

The repository carries placeholder identifiers (`com.example.muxway`).
Put your own bundle identifier and team into `Config/Local.xcconfig`,
which git ignores:

```
MUXWAY_BUNDLE_ID = com.example.muxway
DEVELOPMENT_TEAM = ABCDE12345
CODE_SIGN_STYLE = Automatic
```

Then run the scheme *Muxway* on your iPhone. The watch app and its
widgets are inside the iPhone app; install the watch app from the
iPhone's Watch app. [docs/features/mac.md](docs/features/mac.md) and
[docs/features/testflight.md](docs/features/testflight.md) say more,
including the App Group the watch's widgets need.

In *Settings*, **notify when a pane waits** is on by default; switch on
**the watch may answer and type** if the watch is to send answers, keys
and lines to a pane.

## Connect

On the hub, make a token for the phone:

```sh
muxway hub token create --name phone --read 'alice-laptop/*' --write 'alice-laptop/@build'
```

In the app: *Settings*, **[+ hub]**, the hub's address
(`hub.example.com`; `https://` is assumed), paste the token, *Save*. Or
skip the typing with **[scan a code]**: the hub's web admin page shows a
QR code with every token it creates, and the Android repository's
`scripts/connect-qr.py https://hub.example.com` prints the same code in
a terminal for a token made with the command above. A
`muxway://connect?…` link opened on the phone does the same. The token
goes into the Keychain, on this device only, never synchronised, and is
never shown again. Plain HTTP is accepted only to this device's own
loopback and only in a debug build, which is how a simulator reaches a
test hub.

## Tests

```sh
scripts/swift.sh test                     # the packages' unit and model tests: the Mac's own Swift, elsewhere the pinned container
MUXWAY_CORE=../muxway scripts/e2e.sh      # the suite against a real hub, agent and tmux; with MUXWAY_MAC set, the Mac half too
```

`MUXWAY_MAC` names the Mac's SSH destination; with it the suite also
builds the app and the watch app there and runs the UI tests on
simulators against a throwaway hub through a forwarded loopback port.
See [docs/testing.md](docs/testing.md).

Contributors and AI agents: read [AGENTS.md](AGENTS.md) first.
Security issues: see [SECURITY.md](SECURITY.md).

[Apache License 2.0](LICENSE), like the rest of muxway.
