# Lenses

The lens recognises a pane that runs an AI coding CLI and says what it
is up to. The rules are the Android client's, in
`Packages/MuxwayProtocol` (`Lens`, `ClaudeLens`, `Board`).

- **Who**: Claude Code, Codex, Gemini CLI, Antigravity, OpenCode,
  Copilot CLI, aider, goose, Amp and Cursor, by the pane's command,
  Claude's spark in its title, or the name in the title under an
  interpreter.
- **Four states and a quiet mark**: *waiting* (the pane's notice in the
  listing: `!` permission, `?` question, `z` idle, `✓` done), *working*
  (`⟳`: the hub's last event for the pane, or its screen moving in the
  last ten seconds, unless this client's own typing moved it), *done*
  (`✓`: its turn ended), *quiet*, and *later* (`☾`: parked by the owner,
  which wins over the rest).
- **No second hue**: a waiting pane is the theme's own `bright`, never
  another colour. On the watch it takes the theme's attention hue,
  since a face tints whatever it holds; the glyph and the word carry
  the meaning there.
- **Claude Code on the watch**: its screen is reshaped for a small one
  (the body and the rows it pins), and the choices it draws are offered
  in the reply menu.

Tests: `LensTests`, `ClaudeLensTests`, `BoardTests`.
