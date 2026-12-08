# Files

A file for the program in a pane, from the phone into the host's inbox:
the host's agent writes it under its inbox and the hub answers with the
path, which lands on the input line for the owner to send, as in the
browser and on Android.

## How to use it

- Bring the deck (on a compact screen, the bar's keyboard cell), open the
  line's menu (`..`) and pick **Send a file**: the system's picker, any
  file, 8 MiB at most. While it goes the deck says
  `⇪ shot.png · 2.1 KiB…`; then its path is at the end of the line.
- **Paste** in the same menu: text goes onto the line; an image alone on
  the clipboard (a screenshot) goes to the inbox as a PNG, and its path
  onto the line.

```mermaid
sequenceDiagram
    participant O as Owner
    participant A as App
    participant H as Hub
    participant G as Host agent
    O->>A: Send a file, picks shot.png
    A->>A: at most 8 MiB, the type from the name
    A->>H: POST /v1/panes/{address}/files (multipart, ext png)
    H->>G: the bytes
    G-->>H: ~/.muxway/inbox/…-shot.png
    H-->>A: {"path": "…", "bytes": n}
    A->>A: the path onto the line
    O->>A: send
```

## Security considerations

- A writer's call: a read-only pane has no deck and the model refuses
  before anything leaves; the hub checks the grant again.
- Of the phone's file name only the extension travels, and only when it
  is one short lowercase word (`Files.ext`); the host names the file.
- The size is checked before the file is read into memory and again
  before it leaves; the hub caps it too.
- The path the hub answers is cleaned of control characters before it
  reaches the line, and is only typed when the owner sends the line.
- The file is read with the access the picker granted for that file
  alone and is not kept.

Tests: `ModelTests.testAFileGoesToTheInboxAndItsPathOntoTheLine`,
`testAFileTooLargeEmptyOrForAReadOnlyPaneNeverLeaves`, and the
protocol's `Files` tests.

## Not built yet

Sharing from another app into a pane (a share extension), dropping a
file onto a pane, and showing a file a pane prints (a printed path as a
link, the file sheet). The rules for those are ported and tested
(`Links`, `Markdown`, `Code`, `Changes`).
