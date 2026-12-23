# Sift: design

## Intent

A personal, Granola-like meeting assistant that runs on the owner's Mac. It notices a call, offers to record it, transcribes on-device, has Claude write the notes, and publishes them as a Claude doc. It should feel delightful: one friendly panel at the right moment, and finished notes waiting afterward.

**Goals:** never miss the offer to record; notes that put the owner's action items first, then decisions; low idle cost; nothing lost if a step fails.

**Non-goals:** live transcript, rich-text editing, meeting bots, sync, multiple users, App Store distribution.

**Anti-goals:** capturing any audio before the owner agrees; inventing action items, owners or decisions; losing a recording because Claude was offline; overwriting the owner's edits, in Sift or in the Claude doc, without asking.

## Decisions made by the owner

- Rust core with a Swift shell.
- On joining a call, a floating panel asks whether to start. Nothing is captured before a click. (This replaced an earlier choice to record immediately.)
- The owner's words are labeled separately, and the other side is split into speakers.
- Claude writes the notes. The first destination is a Claude doc, and it must be replaceable.
- Notes can be edited directly and by giving Claude an instruction. Inspired by [Anarlog](https://github.com/fastrepl/anarlog) (MIT, Rust), a local-first Granola alternative.
- Manual control is through Raycast.
- Private GitHub repo.

## Constraints

macOS 26 or later on Apple silicon. No API key: Claude is reached through the installed `claude` CLI and its login. Audio never leaves the Mac; transcript text goes to Claude.

## Approaches

1. **All Swift.** Simplest, since every system API involved is Swift or Objective-C. Recommended, not chosen.
2. **Rust core, Swift shell (chosen).** Rust owns every decision and all state; Swift owns devices, speech and UI. Costs a binding layer (UniFFI).
3. **Blood.** v0.0.19 pre-alpha with no speech or menu bar support. Rejected.

## Architecture

Rust `sift-core`, exposed through UniFFI as an xcframework:

- **detector**: a pure state machine over snapshots of which processes use the mic and speaker.
- **library**: one folder per meeting, a `meeting.json` with its stage, config, retention.
- **transcript**: assigns words to speakers, removes speaker echo from the mic track, groups utterances, renders Markdown.
- **claude**: runs the CLI with a timeout and parses its output.
- **notes**: prompt, JSON schema, Markdown rendering.
- **calendar**: finds the matching event for title and attendees. Best effort.
- **revise**: applies the owner's instruction to the current notes.
- **publish**: a `Publisher` trait (`create`, `update`) with `claude-docs` and `none`.

Swift `SiftKit`: `ProcessMonitor`, `MicRecorder`, `SystemRecorder`, `TrackWriter`, `Transcriber`, `Diarizer`. Swift `Sift`: menu bar item, floating panel, notes window, URL handling, coordinator.

### Detecting a call

Core Audio reports, per process, whether it is using input and output. Polled every 2 seconds.

- **Apps:** Zoom (`us.zoom.`), Slack (`com.tinyspeck.slackmacgap`), Teams (`com.microsoft.teams`), FaceTime (`com.apple.FaceTime`), matched by bundle ID prefix.
- **Browsers:** Chrome, Safari, Arc, Edge, Brave count only when a tab is on a known meeting URL, so voice search does not trigger it. Tabs are read by AppleScript, only while that browser is using the mic. If the owner denies that permission, the browser is not treated as a meeting and the menu says why.
- **Start:** mic in use for 3 seconds.
- **End:** the app has used neither mic nor speaker for 15 seconds, or, for a browser, the meeting tab has been closed that long.
- Declining or stopping suppresses that call until it ends.
- A manual recording ends only when stopped by hand.

### The panel

A non-activating floating panel at the top right that never takes keyboard focus. States:

- **Ask:** "Looks like you're in a Zoom call" with **Start Sift** and **Not now**. After 20 seconds it shrinks to a small pill that stays until the call ends, so a missed prompt is recoverable.
- **Recording:** shown for 3 seconds, then the menu bar item carries the elapsed time.
- **Ready:** the notes title and **Open notes**.
- **Problem:** plain words and **Try again**.

It respects Reduce Motion.

### The notes window

**Open notes** opens the notes in Sift, with a link to the Claude doc. One window, two ways to change the text:

- **Type in it.** The notes are plain Markdown, saved to disk as the owner types.
- **Ask Claude.** A field at the bottom takes an instruction, such as "shorter, and move the budget item to Priya". Claude gets the transcript, the current text including hand edits, and the instruction, and is told to change only what was asked. The editor is read-only while Claude works. The result replaces the text, and Undo restores the version before it.

After the first version, `notes.md` is the source of truth and is never regenerated. Each Claude revision first saves the previous text in `versions/`.

The first version is published automatically. Later changes are sent only by **Update doc**, which updates the same doc. If the doc was changed in Claude since Sift last wrote it, Sift says so and offers **Replace** or **Make a new doc**.

### Recording

Mic through `AVAudioEngine`; call audio through a global Core Audio process tap that excludes Sift. A global tap survives browsers and Slack replacing helper processes mid-call; the cost is that music played during a call is captured too. Each track is a 16 kHz mono 16-bit CAF, which stays readable after a crash. Buffers are placed by host time, with silence filling gaps, so the two tracks stay aligned across device changes. Both recorders restart when the default device changes.

### After the call

`recorded → transcribed → noted → published`. Each stage writes its files before advancing, so a failure resumes where it stopped, on **Try again** or at next launch. An interrupted recording is recovered as `recorded` at launch. Under 15 seconds of speech-free or tiny audio produces no notes: a meeting with an empty transcript stops at `empty`.

1. Transcribe both tracks with `SpeechAnalyzer`, with word times.
2. Split the call track into speakers with FluidAudio. If that fails, use one speaker, "Them".
3. Drop mic utterances that repeat what the call track said at the same time (speakers picked up by the mic).
4. Look up the calendar event overlapping the start. Failure falls back to a title like "Zoom call".
5. Claude writes the notes as schema-checked JSON. No tools, no owner settings loaded.
6. Publish. Claude Docs is only reachable through Claude's connector, so a second call is given only that tool. Sift reads the link from the tool's own result, and compares the Markdown sent with its own copy.

**Notes:** title, summary, your action items, other action items (with owner), decisions, takeaways, open questions. Empty sections are omitted, except that the owner's action items say "Nothing for you."

**Files:** `~/Library/Application Support/Sift/meetings/<id>/`. This avoids Documents, which may sync audio to iCloud. Audio is deleted 7 days after transcription; transcripts and notes are kept.

**Security:** a transcript is untrusted text. The notes step has no tools, and the publish step has one. Residual risk: that tool can edit other docs, so Sift checks that every call targeted a new doc or this meeting's own doc, and reports anything else as a failure. A revision has no tools.

## Raycast

Script commands open `sift://start`, `sift://stop`, `sift://toggle`. Any other URL is ignored.

## Left to the builder

Visual details of the panel, module internals, thresholds for echo removal.
