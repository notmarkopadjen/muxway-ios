# Pane names

The owner's name for a pane, the folder it works in, and the sheet that
sets the name. Parity with the core's web client
(`docs/ui-guideline.md` §1.1, §1.4 *header*, §1.6 *name the pane*), less
what is listed under *Not built yet*.

## What it does

- **The alias is the name.** A pane has an alias when its owner exposed
  it with `muxway expose --name review` or named it from a client. When
  it has one, the alias is what the phone shows first wherever a pane is
  named: the list's row, the strip's tab, a tile's header, the inbox, a
  notification, the add menu and the watch. What the program says about
  itself follows as the status: `review · fixing the build` for a Claude
  pane, `notes · vim · notes.md` for vim. The tab shows the alias alone.
  Without an alias nothing changes: Claude's codename, the command, the
  title (see [lenses](lenses.md)).
- **The folder.** The listing carries `cwd` for a pane whose directory
  lies under one of the host's preview roots, for a writer. A tile's
  header shows its last segment after the directory's colour mark `▌`:
  one of the guideline's twelve colours, by the hub's pins (`GET
  /v1/colours`) or else by a hash of the path (`Colours`). The list's
  row says the directory after the same mark, shortened and in that
  colour (see [the pane list](panes.md), *The directory*), and the name
  sheet says the whole path. A pane outside the roots, a host without
  roots and a read-only token show neither; such a row of the list
  starts with a faint `│`.
- **The name sheet.** *Rename* in the pane's menu (a row, a tab or a
  tile's header held) or in the pane view's bar, for a writable pane on
  a host whose agent names panes (`rename` in `GET /v1/hosts`), opens a
  system sheet with the pane's place and its whole directory over a
  field. What is typed becomes
  a name as it goes (`Lens.aliasOf`: lower case, a blank or `_` to `-`,
  anything else outside `a-z 0-9 -` dropped, 32 at most; `Fix Tests`
  reads `fix-tests`), and the line under it says *will be named
  fix-tests*, or, empty, that the pane goes by its program again.
  *Save* sends it, *Cancel* leaves it. The hub's refusal shows in the
  sheet in words.

```mermaid
sequenceDiagram
    participant O as owner (phone)
    participant M as AppModel
    participant H as hub
    participant A as agent on alice-laptop
    O->>O: Rename, "Fix Tests" typed, shown as fix-tests
    O->>M: rename(key, "fix-tests")
    M->>M: matches [a-z0-9-]{0,32}?
    M->>H: POST /v1/panes/alice-laptop/work/1.0/alias {"alias": "fix-tests"}
    H->>A: alias op (write grant, pane writable, name well formed and free)
    A-->>H: ok, audit record
    H-->>M: 200 {"pane": {...}}
    M->>M: the tile's pane is the answer's
    M->>H: GET /v1/hosts, GET /v1/panes
```

## How to use it

1. Hold a pane's row, tab or header, or open the pane and use the bar.
2. *Rename*. The sheet opens with the current name.
3. Type a name; *Save*. The list, the tab and the header now show it,
   and agents can address the pane as `alice-laptop/@fix-tests`.
4. Clear the field and *Save* to take the name away; the pane goes back
   to its codename or command.

## Not built yet

The Android client's name sheet opens from a tap on the focused tab or
the header's name and also shows the program, the size, the mode and the
folder's whole path; here the sheet is reached from the menu and shows
the place only.

## Security considerations

- A rename changes how a pane is addressed, and a grant that names an
  alias follows the alias. The hub refuses a name another pane of the
  host has (`409 alias_taken`), so a pane under a grant cannot be
  shadowed, and a reader gets `403 read_only`; a writer could do the
  same from the pane's shell with `muxway expose --name` already. The
  phone never renames on its own.
- The name needs the write grant and a writable pane, checked by the
  hub and the agent. The phone offers *Rename* only where the listing
  says `write` and the host says `rename`, and acts on the hub's answer,
  not its own guess.
- The alias is slugged as typed and matched against `[a-z0-9-]{0,32}`
  before the request leaves the phone; the hub and the agent check it
  again. Refusals are shown in fixed words, never echoed as the hub sent
  them.
- `cwd` is a path on the host, sent only to a writer, wherever it lies
  (an agent from before the core's #481, 2026-12-08, sent it only under
  a preview root); listing it still needs a root. The phone shows it shortened on the list's row, its last segment in a
  header and the whole of it in the name sheet, reads it in the list's
  filter, derives nothing but the colour, and never logs or sends it; the listing drops a `cwd` with control
  characters or over the length the protocol allows. A name from a hub
  is shown as text and cannot carry a control character.
- Nothing is logged on the phone. The hub and the agent audit the
  rename with the actor, the pane and the old and new name.

Tests: `LensTests.testAnAliasIsTheNameAndWhatTheProgramSaysBecomesTheStatus`,
`testATypedNameBecomesAnAliasAndTheFolderIsThePathsLastSegment`,
`ColoursTests`, `E2ETests.testS30_namingNeedsAWriteGrantAndAWellFormedNameNoOtherPaneHas`,
`testS30b_aReadOnlyPaneIsNotNamedEvenWithAWriteGrant`,
`testF31_aNamedPaneGoesByItsAliasAndAnyProgramUnderARootCarriesItsFolder`.
