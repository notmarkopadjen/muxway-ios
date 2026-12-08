# Shell helper: the names a shell pane prints are links

**Not built yet.** The rules are ported and tested; no screen calls
them, and the two settings that switch them (*names on the screen are
links*, *suggest the next word in a shell*) are kept and read by
nothing. This page says what the feature is, what of it exists here,
and what it will have to keep.

## What it is, on the other clients

A shell pane is read with the eyes and driven with keys. On the web and
on Android, in a writable shell pane on a host whose owner named preview
roots (`--preview <dir>` on the host's agent), every name of an entry of
the pane's current directory that appears on the screen, after `ls`,
`tree`, `git status` or in prose, is a link: a tap on a directory types
`cd -- 'name'` and Enter, a tap on a file opens it as the person chose
(the file sheet, `cat`, or their own command with `{}` for the quoted
name). While a shell pane is typed into, a **ghost word** draws the rest
of a known line dim after the cursor, for a tap or a swipe to take; and
the input line **completes** a word from the program's commands, the
lines sent before and the words on the screen.

See the Android client's
[shell helper](https://github.com/notmarkopadjen/muxway-android/blob/main/docs/features/shell-helper.md)
and the core's
[shell helper](https://github.com/notmarkopadjen/muxway/blob/main/docs/features/shell-helper.md).

```mermaid
sequenceDiagram
    participant V as pane view (not built)
    participant M as AppModel
    participant H as hub
    M->>H: GET /v1/panes/{address}/dir, If-None-Match (a writer's shell pane with cwd)
    H-->>M: the directory's entries, or 304
    V->>V: Names: runs of the screen equal to a listed name become links
    V->>M: a tap on a directory
    M->>H: POST …/input {"text": "cd -- 'name'"}, then Enter
```

## What exists here

| Piece | Where | State |
|---|---|---|
| reading a directory | `Api.dir`, `GET /v1/panes/{address}/dir` with `If-None-Match`; `Json` reads the entries defensively | ported, tested, called by nothing |
| the names on the screen | `Names`: matching, the quoting, the open modes | ported, tested, called by nothing |
| the ghost word | `Suggest`: the shadow of the line, the confirming cursor row | ported, tested, called by nothing |
| completion | `Complete`: the program's commands, the sent lines, the screen's words | ported, tested, called by nothing |
| the sent lines | `Commands.remembered`: the last lines sent to a shell, kept in the preferences, never one that looks like a secret | **built**: the command row offers them; *forget the sent lines* in Settings empties them |
| the settings | *names*, *suggest* in Settings | kept, read by nothing |

## Security considerations

These hold for the rules as ported and are what a screen built on them
has to keep:

- **A tap types into a shell.** The text is built from a name the host
  listed, never from screen text: a run of the screen is a link only
  where it equals a listed name, so a program in the pane cannot invent
  one. The name is single-quoted with `'` escaped and `--` precedes it;
  names with control characters are never listed. Only a shell pane
  links, by its program.
- **What a stolen token gains.** A write token lists directories under
  the roots, which it could already do by typing `ls`; a reader has no
  `cwd` and is refused; without roots nothing is served.
- **Host data.** The listing's names are matched and shown as text,
  never as markup, bounded in number and length.
- **The ghost sends nothing until taken.** It is drawn from this phone's
  own sent lines and the pane's screen; taking it sends ordinary text
  through the same call, grant and audit. The store of sent lines keeps
  no line that looks like a secret (`Commands.looksSecret`).
- **Logs.** Nothing on the phone.

Tests: `NamesTests`, `SuggestTests`, `CompleteTests`, `CommandsTests`,
`E2ETests.testS26_theDirectoryIsListedForWritersOnHostsWithRootsAndOnlyUnderThemWithNoNameAShellCannotTake`,
`testF28_aWritersShellPaneCarriesItsDirectoryWhoseListingNamesTheEntriesAndFollowsACd`.
