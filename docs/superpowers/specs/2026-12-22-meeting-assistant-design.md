# Sift: design

## Intent

A personal, Granola-like meeting assistant that runs on the owner's Mac. It notices a call, offers to record it, transcribes on-device, has Claude write the notes, and saves them as Markdown files. It should feel delightful: one friendly panel at the right moment, and finished notes waiting afterward.

**Goals:** invisible until it is useful, then well designed and a pleasure to use; never miss the offer to record; notes that put the owner's action items first, then decisions; low idle cost; nothing lost if a step fails.

**Non-goals:** rich-text editing, meeting bots, publishing to Claude Docs or anywhere else (dropped by the owner for now), sync, multiple users, Intel Macs, App Store distribution.

**Anti-goals:** capturing any audio before the owner agrees; inventing action items, owners or decisions; losing a recording because Claude was offline; overwriting the owner's edits, made in Sift or in another editor.

## Decisions made by the owner

- Rust core with a Swift shell.
- On joining a call, a floating panel asks whether to start. Nothing is captured before a click. (This replaced an earlier choice to record immediately.)
- The owner's words are labeled separately, and the other side is split into speakers.
- Claude writes the notes. They are stored as Markdown files on disk. Publishing to a Claude doc was the original destination and has been dropped for now; the files are what any later destination would read.
- Notes can be edited directly and by giving Claude an instruction. Inspired by [Anarlog](https://github.com/fastrepl/anarlog) (MIT, Rust), a local-first Granola alternative.
- Manual control is through Raycast.
- Private GitHub repo.

## Constraints

macOS 26 or later, Apple silicon only. No API key: Claude is reached through the installed `claude` CLI and its login. Audio never leaves the Mac; transcript text goes to Claude.

## Approaches

1. **All Swift.** Simplest, since every system API involved is Swift or Objective-C. Recommended, not chosen.
2. **Rust core, Swift shell (chosen).** Rust owns every decision and all state; Swift owns devices, speech and UI. Costs a binding layer (UniFFI).
3. **Blood.** v0.0.19 pre-alpha with no speech or menu bar support. Rejected.

## Architecture

Rust `sift-core`, exposed through UniFFI as an xcframework:

- **detector**: a pure state machine over snapshots of which processes use the mic and speaker.
- **library**: one folder per meeting, a `meeting.json` with its stage, config, retention.
- **transcript**: assigns words to speakers, removes speaker echo from the mic track, groups utterances, renders Markdown.
- **config**: reads `config.toml` and changes single keys in it, keeping comments.
- **claude**: runs the CLI with a timeout and parses its output. Also reports whether it is missing, signed out or ready, and runs its installer and sign-in.
- **notes**: prompt, JSON schema, Markdown rendering.
- **calendar**: finds the matching event for title and attendees. Best effort.
- **archive**: lists, reads and searches past meetings in the notes folder.
- **revise**: applies the owner's instruction to the current notes.

Swift `SiftKit`: `ProcessMonitor`, `MicRecorder`, `SystemRecorder`, `TrackWriter`, `Transcriber`, `Diarizer`. Swift `Sift`: menu bar item, floating panel, notes window, URL handling, coordinator.

### Detecting a call

Core Audio reports, per process, whether it is using input and output. Polled every 2 seconds.

- **Apps:** Zoom (`us.zoom.`), Slack (`com.tinyspeck.slackmacgap`), Teams (`com.microsoft.teams`), FaceTime (`com.apple.FaceTime`), matched by bundle ID prefix.
- **Browsers:** Chrome, Safari, Arc, Edge, Brave count only when a tab is on a known meeting URL, so voice search does not trigger it. Tabs are read by AppleScript, only while that browser is using the mic. If the owner denies that permission, the browser is not treated as a meeting and the menu says why.
- **Start:** mic in use for 3 seconds.
- **End:** the app has used neither mic nor speaker for 15 seconds, or, for a browser, the meeting tab has been closed that long. A browser call also ends when its mic has been idle for 10 minutes, so a call tab left open with music playing does not record forever.
- Joining a browser call with the mic off does not prompt until the mic is turned on.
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

**Open notes** opens the notes in Sift, with **Show in Finder**. One window, two ways to change the text:

- **Type in it.** The notes are plain Markdown, saved to disk as the owner types.
- **Ask Claude.** A field at the bottom takes an instruction, such as "shorter, and move the budget item to Priya". Claude gets the transcript, the current text including hand edits, and the instruction, and is told to change only what was asked. The editor is read-only while Claude works. The result replaces the text, and Undo restores the version before it, as long as nothing was typed since.

After the first version, `Notes.md` is the source of truth and is never regenerated. Each Claude revision first saves the previous text in the meeting's data folder.

The file may also be edited in another app. Sift reloads it when it changes on disk, and never saves over a version it has not read: if both sides changed, Sift's text is saved beside it as a dated `Notes (Sift copy …).md`, and Sift says so.

### During a call

While recording, the library has a **Now** entry with a notepad and a live transcript.

- **Notepad.** Plain Markdown, saved as the owner types. Claude is told to build the notes around it and to cover every point in it. The original is kept as `My Notes.md`. A call with typed notes but no speech still gets notes.
- **Live transcript.** Made by reading the two recording files as they grow, so it cannot affect the recording, and opening it late catches up from the start. It runs only while visible. It separates the owner from everyone else, and speakers are told apart only in the final transcript, which is always made again from the whole recording.
- When the call ends, the view waits and then opens the finished notes in the same place, unless the owner has moved to another meeting.

### Past meetings

The same window has a sidebar of past meetings, newest first and grouped by day, with a search field that matches titles, notes and transcripts. Selecting one shows its notes, editable as above, and its transcript, read-only. It also opens from the menu bar and `sift://library`.

The list is read from the notes folder, not a database. `Notes.md` starts with front matter (`id`, `title`, `date`, `app`, `attendees`), so a folder can be renamed or restored from a backup and still work. A meeting whose audio or state is gone can still be read, edited and revised. A folder without valid front matter is listed by its name. Deleting a folder in Finder removes it from the list. Apart from `tags`, Sift never rewrites the front matter, so keys added by other apps survive. Recordings still waiting for a transcript or notes appear at the top with **Try again**.

### Tags

Tags are a `tags` list in the front matter of `Notes.md`, in the form Obsidian reads: lowercase, with words joined by hyphens. Claude picks one to three with the notes, and is given the existing tags so it reuses them. The owner can add and remove tags, or ask Claude for some on a meeting that has none. Changing tags rewrites only that entry. `#tag` in the search field matches the whole tag and combines with other words.

### Asking about past meetings

**Ask Your Meetings** in the sidebar answers questions from the notes folder. Every meeting's notes are sent when they fit in about 60,000 tokens. Otherwise Sift sends the ones that share words with the question, then the latest, and tells Claude that some were left out. The full transcripts of up to four related meetings go along. Claude has no tools, is told to answer only from the meetings, and returns the ones it used, which Sift shows as links. A conversation is kept in memory until Sift quits.

### People

Attendees are stored in the front matter as `Name <email>`, or one of the two when that is all the calendar gives, with the event's `location` and an `event` link. Rooms and people who declined are left out. A link is kept only if it really goes to Google Calendar. When there is only an address, the name shown is made from it.

The people button under the title opens a card with the event and everyone in it, by organization. Choosing someone shows their address, the meetings they share with the owner, and a question to ask Claude about them. People are matched across meetings by email, or by name when either meeting has no address.
||||||| 295dcf5

### Past meetings in other apps

`sift-mcp`, a separate program inside the app bundle, serves past meetings over MCP on stdin and stdout: `search_meetings`, `read_notes`, `read_transcript` and `list_tags`. It uses the core's archive and reads `config.toml` on every call, so it works while Sift is closed and follows the notes folder when it moves.

It is read-only. A transcript is untrusted text, and an app that reads one should not get tools from Sift that can act on it. Edits would also compete with the open editor. Long transcripts are returned in parts, because clients limit the size of a result.

Nothing is connected by default. Setup has an optional step that connects Claude Desktop and Claude Code after a click, and Settings leads to the same step. A path left by a copy of Sift in another place is replaced; a different server named `sift` is not. Claude Code is connected by running `claude mcp add`. Claude Desktop has no command for it, so Sift adds its one entry to `claude_desktop_config.json`, keeping everything else and the file's permissions, and leaves a file it cannot parse alone. People report that Claude Desktop sometimes drops entries from that file, so Sift checks again whenever it becomes active. The program is a separate crate so that the SDK's async runtime stays out of the app.

### Templates

A template says when to use it and which sections to add to the usual notes. Each is a Markdown file in `~/Library/Application Support/Sift/templates/`, edited in Settings. Sift starts with five and does not bring back ones the owner deletes. Claude gets all of them with each call and follows the one that clearly fits, or none. **Rewrite Notes** writes a meeting's notes again from its transcript with a chosen template. It replaces hand edits, and can be undone like any other change Claude makes.

### Deleting

**Move to Trash** is the default, from the toolbar, the context menu, or the Delete key in the sidebar. It moves the meeting's notes folder, and any recording and earlier versions Sift still keeps, to the macOS Trash, and offers **Undo**. **Delete Immediately** is only in the context menu, and asks for confirmation first.

### Recording

Mic through `AVAudioEngine`; call audio through a global Core Audio process tap that excludes Sift. A global tap survives browsers and Slack replacing helper processes mid-call; the cost is that music played during a call is captured too. Each track is a 16 kHz mono 16-bit CAF, which stays readable after a crash. Buffers are placed by host time, with silence filling gaps, so the two tracks stay aligned across device changes. Both recorders restart when the default device changes.

### After the call

`recorded → transcribed → noted`. Each stage writes its files before advancing, so a failure resumes where it stopped, on **Try again** or at next launch. An interrupted recording is recovered as `recorded` at launch. Under 15 seconds of speech-free or tiny audio produces no notes: a meeting with an empty transcript stops at `empty`.

Without a connection, Claude hangs instead of failing, so Sift checks first. Offline, it still transcribes, says once that the notes will wait, and continues when the connection returns. Other failures are reported once and retried every 10 minutes. A recording without notes can be deleted from the sidebar.

1. Transcribe both tracks with `SpeechAnalyzer`, with word times.
2. Split the call track into speakers with FluidAudio. If that fails, use one speaker, "Them".
3. If the call was ever played through speakers, drop the words in the mic track that repeat, in order and within a second, what the call track said. This works word by word, because the recognizer often runs echo together with the owner's own words. Mark the rest that overlap call speech as "may be echo"; Claude is told not to base the owner's action items on those alone. Audio echo cancellation can be added later, since the audio is kept for 7 days.
4. Look up the calendar event overlapping the start. Failure falls back to a title like "Zoom call".
5. Claude writes the notes as schema-checked JSON. No tools, no owner settings loaded.
6. Write `Notes.md` and `Transcript.md`.

**Notes:** title, summary, your action items, other action items (with owner), decisions, takeaways, open questions. Empty sections are omitted, except that the owner's action items say "Nothing for you."

**Files:** each meeting gets a folder in `~/Sift/`, named like `2026-12-22 1400 Weekly sync`, holding `Notes.md` and `Transcript.md`. The location is changed from Settings or the menu, which offers to move the existing meetings. Either all of them move or none do, and other files in the old folder are left alone. Audio and state live in `~/Library/Application Support/Sift/meetings/<id>/`, so audio is not synced if the owner points the notes at iCloud or Obsidian. Audio is deleted 7 days after transcription by default; transcripts and notes are kept.

**Security:** a transcript is untrusted text, so writing and revising notes run with no tools. The calendar lookup is given one read-only tool and never sees the transcript.

## Permissions and first run

Signed with the owner's Apple Development certificate, so macOS remembers permissions across rebuilds.

First run is a sequence of steps, one idea each, for someone who has never opened Terminal: what Sift does, microphone, call audio, speech model, Claude, browser tabs (optional), notes folder, past meetings in Claude (optional), Raycast (optional, and only if it is installed), open at login, and where Sift lives. What is already in place shows as done. Every step can be left for later, and the last one lists what is still missing. Setup resumes where it stopped, because macOS can ask to reopen an app when a permission changes. Permissions are checked again whenever Sift becomes active, so coming back from System Settings is enough.

- **Call audio** has no permission API, so Sift plays a chime and listens for it. The sound is checked in memory and never written. The last result is remembered, and corrected by real calls.
- **Claude** is one of not installed, signed out, or ready, from `claude auth status`. Installing runs Anthropic's own installer, only after a click on a button that names it. Signing in runs `claude auth login`, which opens Anthropic's page in the browser; Sift never sees a password or token. If the browser shows a code instead, the same command is opened in Terminal.
- **Browser tabs** are allowed per browser. If skipped, macOS asks the first time that browser uses the mic.
- **Consent:** the call audio step says once that Sift does not announce itself and that some places require everyone's consent.

Without the system audio permission macOS delivers silence and no error, so Sift warns when the call track stays silent while an app is playing sound.

## Settings

A standard window (⌘,) covering every key in `config.toml`, plus open at login, showing in the Dock, and running setup again. Changes apply at once. Only the changed key is rewritten, so other keys and comments survive, and a change that would leave the file unreadable is refused. The file stays supported; edits made by hand are read at launch.

**Show in the Dock and app switcher** is off by default. macOS ties the two together. With it off, Sift is there only while one of its windows is open. With it on, switching to Sift or clicking its Dock icon with nothing open shows the library; the panel, the menu bar menu and background links do not.

## Raycast

A small extension opens `sift://start`, `sift://stop`, `sift://toggle`, `sift://library`, `sift://notepad`. Any other URL is ignored.

Sift carries the extension inside the app and adds it to Raycast in one click. Raycast has no public way for another app to do this, so Sift does what Raycast's own `ray` command does: it copies the extension to `~/.config/raycast/extensions/sift` and opens a `raycast://cli/sift/build-success` link. A later Raycast could change that without warning. The files are plain JavaScript in the layout `ray build` produces, so building Sift needs no Node. Raycast lists the extension as a local one until it is published in its store.

## Left to the builder

Visual details of the panel, module internals, thresholds for echo removal.
