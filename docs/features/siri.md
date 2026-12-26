# Siri and Shortcuts

**Unbuilt: written on a machine without Xcode. Not yet compiled against
the App Intents SDK and never spoken to.** This page is changed when a
macOS run has built it and the owner has tried it.

On iOS the system's assistant is the wake word: muxway has none of its
own and keeps no microphone open. The app offers four actions to Siri
and to the Shortcuts app. They run inside the app, with its one model.

| Action | Say | Does | A locked phone |
|---|---|---|---|
| What's waiting | "How are my sessions going" | names the panes that wait, the longest first, four at most, the rest counted | answered, from the saved board, with its age |
| Pane status | "How is *deploy* in my sessions" | what one pane does; a question with its answers | the same |
| Open pane | "Open *deploy* in my sessions" | opens the app on that pane | asks for the unlock |
| Answer a pane | "Answer *deploy* in my sessions", then the answer | sends one of the answers the question offers, after asking aloud | refused until unlocked |

A phrase names the app and carries one parameter, so the answer is asked
for after the pane. iOS 27.3 is reported to let Siri pick a marked
action from free speech; the 27.3 beta's SDK has no such marking
(read on 2026-12-10), so it is not here.

**The app's name, spoken.** The system offers an app only sentences
that name it, and "muxway" is a made-up word: Siri does not write it
down as one, and its short forms are heard as a contact's name. So the
app also answers to a plain word, **Sessions**
(`INAlternativeAppNames` in `project.yml`), and the sentences are
built so that the word stands where it is said anyway:

| Action | Every sentence |
|---|---|
| What's waiting | "How are my sessions going" · "How are my sessions doing" · "How are my sessions" · "Check my sessions" · "What's waiting in my sessions" |
| Pane status | "How is *deploy* in my sessions" · "Check *deploy* in my sessions" · "Status of *deploy* in my sessions" · "Pane status in my sessions" (Siri asks *Which pane?*) |
| Open pane | "Open *deploy* in my sessions" |
| Answer a pane | "Answer *deploy* in my sessions" |

An app may declare three such names and is not installed with a
fourth, so *Mux Way* gave its place. **Max Way** and **Mux** stay and
stand for the app wherever *sessions* does, and "Ask muxway what's waiting",
"Ask muxway how *deploy* is", "Ask muxway about *deploy*" and "Answer a
question in muxway" are still taken.

**Not known until spoken to:** whether Siri takes so ordinary a word
for an app over its own reading of the sentence. The phrases are
compiled and the name is in the app; saying them to a phone is the
owner's hand check.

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
    O->>S: "How are my sessions going"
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
    O->>S: "Answer deploy in my sessions"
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
whose names are heard the same; else those whose names begin with those
words. *Heard the same*: letters and digits in any case, letters apart
from digits, and a number's word as its digits up to twenty, so
`web-api-2`, "Web API 2" and "web api two" are one name and `build12`
is "build twelve". More than one is handed back and Siri asks which.
Resolving a name makes no request.

A tmux name is often no word, so the system is also handed the other
ways a name is said, beside the name: for `web-api-2`, "web api 2" and
"web api two". They are made of the name's own letters and digits and
of nothing else. An answer is not read this way: "two" is not the
choice `2`.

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
  The other ways a name is said are that name's letters and digits with
  spaces, two at most.
- **A sentence of plain words** is easier to say by accident, or by
  someone within earshot, than one with a made-up word in it. What it
  reaches is unchanged: a read says names and states, and only with the
  switch on; an answer still needs its own switch, the unlocked phone
  and the spoken yes.
- **A pane's key** from Shortcuts must fit the key's grammar and be
  listed.
- Nothing is logged, and nothing is put in the system's index.

## Tests

`AskedTests`, `WriteLimitTests`, `ModelTests` (Linux): names as they
are heard and the other ways they are said, a hostile name, choices,
what is said, ages, a stale board, the switches, the limit, the outside
check, a model started without its tokens. `VoiceTests` (hosted in the
app, on the Mac): every action with the switch off, the unlock policies,
a read from a fresh listing, names resolved only to listed panes, each
refusal before the confirmation, an answer sent once, the plain word
among the app's names, the phrase count under the system's.

**Not tested by a machine:** Siri itself. It cannot be driven by a
script; the actions are called directly. Speaking to it, locked and
unlocked, is the owner's hand check.
