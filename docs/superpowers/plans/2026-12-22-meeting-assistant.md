# Sift Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. The owner chose autopilot with implementation in the main session.

**Goal:** A menu bar app that offers to record calls, transcribes them locally, and saves Claude-written notes as Markdown files.

**Architecture:** Rust core (state and decisions) behind UniFFI; Swift shell (audio, speech, UI).

**Tech Stack:** Rust 1.97, UniFFI 0.33, Swift 6.2 tools, SwiftUI/AppKit, Speech, Core Audio, FluidAudio 0.18.

**Spec:** `docs/superpowers/specs/2026-12-22-meeting-assistant-design.md`

## Global Constraints

- macOS 26+, Apple silicon only (`arm64`). No API key; only the `claude` CLI.
- No audio capture before the owner agrees.
- Comments only where a future editor would otherwise break something; three lines at most.
- American spelling. No attribution lines in commits.
- `cargo fmt --check`, `cargo clippy -- -D warnings`, `cargo test`, `swift test` all pass.

## Review Focus

1. The mic hears the speakers, so the other side's words appear as the owner's: echo is removed (Task 2).
2. The owner joins, declines, and stays in the call: no second prompt (Task 1).
3. AirPods connect mid-call: recording continues and stays aligned (Task 5).
4. `claude` is missing, logged out, or hangs: the meeting keeps its stage and can be retried (Task 3).
5. The app crashes or the Mac restarts mid-recording: the meeting is recovered at launch (Task 2).

## Task 1: Detector (`core/src/detector.rs`)

Produces `Detector::observe(&mut self, Snapshot, now_ms: u64) -> Option<DetectorEvent>`, `suppress(&mut self)`, `needs_tabs(bundle_id) -> bool`; `Snapshot { processes: Vec<AudioProcess { bundle_id, input, output }>, meeting_browsers: Vec<String> }`; `DetectorEvent::{Joined { app }, Left}`.

- [ ] Tests: joined after 3 s and not before; muted app with output only stays joined; left after 15 s idle; a brief gap does not leave; browser without a meeting tab never joins; browser leaves when its tab closes; suppressed call does not rejoin until idle; Chrome helper IDs match; unknown apps ignored; clock going backward does not panic.
- [ ] Implement, run `cargo test`, commit.

## Task 2: Library and transcript (`core/src/{library,config,transcript}.rs`)

Produces `Library::{begin, finish, discard, save_transcript, list, recover, purge_audio}`, `Stage::{Recording, Recorded, Empty, Transcribed, Noted}`, `Word { text, start, end }`, `Turn { speaker, start, end }`, `build(mic, system, turns) -> Vec<Utterance>`, `render`.

- [ ] Tests: words go to the overlapping turn, or the nearest; speakers numbered by first appearance; no turns gives "Them"; echo dropped while a genuine short "yes" at another time is kept; same-minute meetings get distinct folders; IDs that are not a single path component are rejected; `Recording` becomes `Recorded` on recover; purge keeps untranscribed audio; a corrupt `meeting.json` does not hide other meetings; an invalid config is an error, not silently defaulted.
- [ ] Implement, test, commit.

## Task 3: Claude, notes, calendar (`core/src/{claude,notes,calendar}.rs`)

Produces `Claude::run(Request) -> Result<Output>`, `Notes` with `render_markdown(&self)`.

- [ ] Tests use a fake `claude` shell script: success; non-zero exit; hang killed at the timeout; large stdin and stdout do not deadlock; missing binary has a helpful error; calendar failure is not fatal; titles with `/`, `:` or leading dots make safe folder names; two meetings with the same title and minute do not collide.
- [ ] Implement, test, commit.

## Task 3b: Edit and revise (`core/src/revise.rs`)

Produces `Library::{read_notes, write_notes}`, `revise(meeting_id, instruction) -> Result<String>`, `undo_revision(meeting_id) -> Result<String>`; `write_notes(meeting_id, text, based_on) -> Result<Saved>`, `Saved::{Written, KeptCopy}`.

- [ ] Tests: hand edits reach the revision prompt; previous text saved before replacing; undo restores it; failed or empty revision leaves the notes untouched; a file changed on disk since it was read is not overwritten and Sift's text is kept as a copy; a deleted or moved notes folder gives a clear error.
- [ ] Implement, test, commit.

## Task 3c: Archive (`core/src/archive.rs`)

Produces `Archive::{list() -> Vec<ArchivedMeeting>, search(query) -> Vec<ArchivedMeeting>, read(folder) -> MeetingText { notes, transcript }}`; `ArchivedMeeting { folder, id: Option, title, date, app, attendees, snippet: Option }`. Task 3b's `read_notes`, `write_notes` and `revise` take the folder, so they work when the state is gone.

- [ ] Tests: newest first; renamed folder still found; missing or broken front matter falls back to the folder name; notes without a transcript and the reverse; search ignores case and matches notes and transcripts; non-UTF-8 and unrelated files do not break the list; editing keeps the front matter; a folder outside the notes folder is rejected; 1,000 meetings list and search in under a second.
- [ ] Implement, test, commit.

## Task 4: UniFFI API and xcframework (`core/src/lib.rs`, `scripts/build-core.sh`)

Produces the `Sift` object: `new(data_dir, owner_name)`, `observe`, `suppress`, `begin`, `finish`, `discard`, `save_transcript`, `process`, `read_notes`, `write_notes`, `revise`, `undo_revision`, `archive`, `search`, `list`, `pending`, `purge_audio`.

- [ ] Test: full `process` run with the fake CLI, including resume from `Transcribed`, and never rewriting existing notes.
- [ ] Build script, `swift build` links, commit.

## Task 5: Audio (`app/Sources/SiftKit`)

- [ ] Tests for `TrackWriter`: gap filled with silence; overlap not duplicated; sample rate converted; file readable without closing.
- [ ] Implement recorders, process monitor and tab reader, commit.

## Task 6: Transcription and speakers (`Transcriber.swift`, `Diarizer.swift`)

- [ ] End-to-end test behind `SIFT_E2E=1`: audio made with `say` in several voices becomes a transcript with separate speakers.
- [ ] Implement, commit.

## Task 7: App, panel, Raycast, packaging, CI

- [ ] URL parsing test; panel states rendered to images and checked by eye.
- [ ] Library window: sidebar grouped by day, search, notes and transcript tabs, refresh when the folder changes.
- [ ] Notes editing in that window: Markdown editor, instruction field, Undo, **Show in Finder**, reload when the file changes on disk. Pending edits are saved on close and quit.
- [ ] Coordinator, panel, menu, `scripts/build-app.sh` (bundle, Info.plist, signing), `raycast/`, README, CI (Rust on Ubuntu, app on macOS 26).
- [ ] Real run: `say` audio through transcription, and real Claude notes, ending in Markdown files. Commit.
