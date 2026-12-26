# Lenses

A lens knows one program, an AI coding agent that runs in tmux, and
tells the rest of the app what its pane is up to. The lens names every
harness the other clients name and paints them with the same states;
the one that also reshapes a screen is Claude Code's. The rules are the
Android client's, ported with their tests, in `Packages/MuxwayProtocol`
(`Lens`, `ClaudeLens`, `Board`); nothing else in the app knows what they
look for.

## Every harness, named

A pane is Claude Code's when its command is `claude` or its title starts
with one of Claude's sparks (`✳ ✶ ✻ ✽ ✢`; Claude leads its title with
one and follows it with what it is on). **A known shell is never a
harness**: a title outlives the program that wrote it, so where the
command is `bash`, `zsh`, `fish`, `sh`, `dash`, `ash`, `ksh`, `tcsh` or
`csh` the title is not asked, and a shell Claude has exited to is a
shell again, by its name, its mark and the commands above the line
(issue #58; the shared rule is the core's muxway#518). Under any other
command (a version number, `node`) the spark still names Claude. The other AI CLIs are known by
their command, or by their name in the title when they run under an
interpreter (`node`, `bun`, `deno`, `python`, `python3`, `uv`), the
web's table:

| Agent | command | in the title |
|---|---|---|
| Claude | `claude`, or a spark leading the title of anything but a shell | |
| Codex | `codex` | |
| Gemini | `gemini` | `gemini` |
| Antigravity | `agy` | `antigravity` |
| OpenCode | `opencode` | |
| Copilot | `copilot` | `copilot` |
| aider, goose, Amp, Cursor | `aider`, `goose`, `amp`, `cursor-agent` | |

Claude's mark, a spark drawn with strokes rather than typed, stands
before its name in the list and a tile's header. An agent is named with
the status it writes into its title after a dot (`Claude · fixing the
build`); a tab shows the status alone. Any other pane is its command,
then the title when that adds something: `vim · notes.md`, `zsh`. A pane
its owner named goes by its alias first, and what the program says
becomes the status (see [pane names](pane-names.md)).

## The states

| State | When | Glyph |
|---|---|---|
| later | the listing carries `later`: the owner parked the pane (see [notifications](notifications.md#later)); wins over the rest | `☾`, dim |
| waiting for you | the listing carries a notice: `permission`, `question`, `idle`, `done`; except an `idle` one on an agent's pane whose screen moved in the last 10 s, which is the agent's own background work and counts as working | `!` `?` `z` `✓`, in the theme's `bright` |
| working | an agent's pane whose last event from the hub was `working` (the agent's hook on a submitted prompt, or the host's watcher), or whose screen changed in the last 10 s by itself while the app reads it | `⟳` |
| done | an agent's pane that neither waits nor works and whose listing carries `done_at`: its turn ended. It calls for nothing | `✓`, plain |
| quiet | anything else | `·` in the list, nothing elsewhere |

A change this client caused is not the program working: the first read
of a pane fills its screen, and what a pane prints within three seconds
of this app typing into it or sizing it is this app's own doing.

The glyph stands in the list's rows, in the strip's tabs, in a tile's
header with the word (`? question`, `⟳ working`), in the inbox, in a
notification's title and on the watch. A waiting pane is the theme's
own `bright`, never another colour; on the watch it takes the theme's
attention hue, since a face tints whatever it holds, and the glyph and
the word carry the meaning there.

```mermaid
stateDiagram-v2
    [*] --> Quiet
    Quiet --> Working: working event, or the read pane's screen changes
    Working --> Quiet: 10 s without a change, and no working event
    Working --> Done: the turn ends (done_at)
    Quiet --> Waiting: a notice arrives
    Working --> Waiting: a notice arrives
    Done --> Waiting: a notice arrives
    Waiting --> Quiet: the notice cleared (working hook, or input from a client)
    Quiet --> Later: the owner parks the pane
    Waiting --> Later: the owner parks the pane
    Working --> Later: the owner parks the pane
    Later --> Quiet: woken, nothing underneath
    Later --> Waiting: woken, a notice underneath
```

Why not the listing's `activity`: it is tmux's window activity, shared
by every pane of the window, so with four agents in one window it would
mark all four as working whenever one printed. The event feed is per
pane. It needs the harness's hooks on the host (`muxway hooks
<harness>`), or the host's watcher for a harness without them; without
either only a pane the app is reading counts its own screen's changes.

## Claude Code on the watch

Claude Code ends its screen with chrome: the last turn's summary,
notices, rules, the input box and a footer. `ClaudeLens` keeps the
conversation for a small screen, with the input box's rows pinned under
it when someone typed into it, and the numbered choices Claude draws
(`1.` `2.` `3.`) are offered in the watch's reply menu (see
[the watch](watch.md)). The command row of the pane view asks the lens
whose commands to show.

## Not built yet

Codex's and Antigravity's own marks, which the Android client draws:
here those agents are named by word alone.

## Security considerations

The lens reads fields the app has already filtered (title, command,
notice kind, `done_at`, `later`) and the time of a screen's last change.
A pane can at most make itself look like an agent or look busy; it
cannot make the app do anything. A pane that looks like Claude's gets
Claude's command row, and a tap there sends a fixed slash command,
nothing else; the watch's choices from Claude's screen go through the
phone's gate like any other answer.

Tests: `LensTests`, `ClaudeLensTests`, `BoardTests`.
