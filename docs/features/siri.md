# Siri and Shortcuts

**Unbuilt: written on a machine without Xcode. Not yet compiled against
the App Intents SDK and never spoken to.** This page is changed when a
macOS run has built it and the owner has tried it.

On iOS the system's assistant is the wake word: muxway has none of its
own and keeps no microphone open. The app offers four actions to Siri
and to the Shortcuts app. They run inside the app, with its one model.

| Action | Say | Does | A locked phone |
|---|---|---|---|
| What's waiting | "Ask muxway what's waiting" | names the panes that wait, the longest first, four at most, the rest counted | answered, from the saved board, with its age |
| Pane status | "Ask muxway how *deploy* is" | what one pane does; a question with its answers | the same |
| Open pane | "Open *deploy* in muxway" | opens the app on that pane | asks for the unlock |
| Answer a pane | "Answer *deploy* in muxway", then the answer | sends one of the answers the question offers, after asking aloud | refused until unlocked |

A phrase names the app and carries one parameter, so the answer is asked
for after the pane. iOS 27.3 is reported to let Siri pick a marked
action from free speech; the 27.3 beta's SDK has no such marking
(read on 2026-12-10), so it is not here.

**The app's name, spoken.** "muxway" is a made-up word and Siri does
not write it down as one. The app declares three other names that
stand for it in every phrase: **Max Way**, **Mux Way** and **Mux**
(`INAlternativeAppNames` in `project.yml`). "What's waiting in Max
Way" and "Ask Mux what's waiting" are the same question.

**Siri cannot speak first.** It answers when asked. Being told that a
pane finished is push
([core #464](https://github.com/notmarkopadjen/muxway/issues/464)).

## Off until switched on

Settings → *Siri and widgets*:

- **Siri and Shortcuts may read the panes** (off). Off: every action
  says so and the app hands the system no pane at all.
- **Siri may answer a question** (off, and only with the first on).

A notice's own text is said only with *show the pane's text in a
notification* on: one decision for everything that leaves the app.

## A read

```mermaid
sequenceDiagram
    participant O as Owner
    participant S as Siri
    participant I as Intent (in the app)
    participant M as AppModel
    participant H as Hub
    O->>S: "Ask muxway what's waiting"
    S->>I: perform
    I->>M: Siri may read?
    alt the hubs answer (unlocked, connected)
        M->>H: GET /v1/hosts, /v1/panes (if the listing is older than 10 s)
        I-->>S: "2 panes wait. deploy asks a question. Yes, or no. shop is done."
    else locked since the app was started, or no connection
        I-->>S: the saved board, "That is as of 4 minutes ago."
    else the saved board is older than ten minutes
        I-->>S: "The board is stale…" and nothing of it
    end
```

A token is readable only while the phone is unlocked. An app that iOS
starts on a locked phone therefore has no connection and answers from
the board it last saved, saying how old it is.

## An answer

```mermaid
sequenceDiagram
    participant O as Owner
    participant S as Siri
    participant I as Intent (in the app)
    participant M as AppModel
    participant H as Hub
    O->>S: "Answer deploy in muxway"
    S->>I: which pane? (from the board the phone holds, no request)
    S->>O: which answer? (the question's own, nothing else)
    S->>I: perform (the system asked for the unlock)
    I->>M: may read? may answer? under the limit?
    M->>H: GET /v1/panes
    I->>I: listed? writable? asking? is that one of its answers?
    I->>O: "Answer deploy with yes?"
    O-->>I: yes
    I->>M: answerFromOutside
    M->>H: GET /v1/panes
    M->>M: still listed, writable, offering "yes"?
    M->>H: POST /v1/panes/…/answer {"choice":"yes"}
    I-->>S: "Answered yes"
```

What is sent is the listed choice, never what was heard: "Yes." means
`yes` only if exactly one listed answer reads that way.

## A pane's name

A spoken name means the pane whose name it is exactly; else the panes
whose names read the same (letters and digits, any case); else those
whose names begin with those words. More than one is handed back and
Siri asks which. Resolving a name makes no request.

## Security

- **What an attacker gains.** Someone within earshot of an unlocked
  phone could answer a question with one of its own answers, if the
  owner switched that on, and only by saying yes to the spoken
  confirmation. No text is typed, no key is sent, no pane's screen is
  read out.
- **Grants.** None new: a read needs the token's read grant, an answer
  its write grant, and the hub refuses as it always does.
- **The checks before a voice answer**, in order: the device unlocked
  (the system's, declared by the action), *Siri may read*, *Siri may
  answer*, one a second and ten a minute (`WriteLimit`, the watch's
  limit), a fresh listing, the pane listed, writable and asking, the
  choice one of its own, the spoken confirmation, and then
  `Outside.mayAnswer` on another fresh listing.
- **What leaves the app**, only with the switch on: pane names, states,
  kinds, a question's answers, and a notice's text only with the
  notification setting. Siri may process what it is given away from the
  phone; Settings says so beside the switch.
- **What never leaves:** a token, a hub's address, a pane's screen.
- **Hostile names and text** pass `Speech.plain` before they are said or
  handed to the system: printable letters, digits and plain punctuation,
  capped. A pane named like a command is a name.
- **A pane's key** from Shortcuts must fit the key's grammar and be
  listed.
- Nothing is logged, and nothing is put in the system's index.

## Tests

`AskedTests`, `WriteLimitTests`, `ModelTests` (Linux): names, choices,
what is said, ages, a stale board, the switches, the limit, the outside
check, a model started without its tokens. `VoiceTests` (hosted in the
app, on the Mac): every action with the switch off, the unlock policies,
a read from a fresh listing, names resolved only to listed panes, each
refusal before the confirmation, an answer sent once.

**Not tested by a machine:** Siri itself. It cannot be driven by a
script; the actions are called directly. Speaking to it, locked and
unlocked, is the owner's hand check.
