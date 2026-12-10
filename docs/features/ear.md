# The ear

**Not built.** The plan's answer for speech (question 12): on iOS the
ear is the system's own announcing of notifications once there is push,
and nothing of the app's before. The rules that choose what is said are
ported with the rest (`Speech`); nothing calls them.

## Asked through Siri

Since the plan of 2026-12-09 the owner can **ask**: "what's waiting",
"how is *deploy*", and answer a question, through Siri and Shortcuts
([siri.md](siri.md)). Siri is the wake word; the app keeps no microphone
open. What is said for a pane is `Speech.line`, the rule the ear was
ported with. Being **told** without asking still waits for push.
