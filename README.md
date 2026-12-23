<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/sift-dark.svg">
    <img src="docs/images/sift-light.svg" alt="Sift" height="80">
  </picture>
</h1>

A self-hosted meeting assistant for the Mac. Sift lives in the menu bar, notices when you join a call, and asks whether to take notes. After the call it transcribes the audio on your Mac, has Claude write the notes, and saves them as Markdown files you can browse, search and edit.

## Install

You need a Mac with Apple silicon, macOS 26 or later, Xcode and [Rust](https://rustup.rs) to build Sift, and a paid Claude plan.

```sh
scripts/build-app.sh --install
```

The first time it opens, Sift walks you through setup: the microphone, call audio, the speech model, and Claude, which it can install and help you sign in to. You can skip a step and finish it later.

## Use

- **Join a call** on Zoom, Slack, Teams, FaceTime, or a meeting page in Chrome, Safari, Arc, Edge or Brave. Choose **Start Sift**, or ignore the prompt and it shrinks out of the way. Nothing is recorded until you say yes.
- **Take your own notes** during the call, if you like. Choose **Open Notepad** and jot down a few words. Claude builds the notes around them and fills in the rest, and your original stays under **My Notes**. A live transcript runs beside the notepad.
- **Leave the call** and the notes appear a minute or two later.
- **Edit the notes** by typing, or press ⌘K and tell Claude what to change.
- **Tags** are added by Claude, which reuses the ones you already have. Add or remove your own under the title, click one to see every meeting with it, or type `#` in the search field. They work in Obsidian too.
- **Delete a meeting** with the Trash button, or press Delete in the sidebar. Right-click for **Delete Immediately**, which skips the Trash. Both also remove the recording.
- **Raycast:** add the `raycast` folder under Settings → Extensions → Script Commands for start, stop, toggle, notepad and open.

Sift does not tell the other people on the call that it is recording. Some places require everyone's consent, so ask first.

Good to know:

- Sift hears everything your Mac plays during a call, including music.
- It keeps hearing your microphone while you are muted in the call app.
- With headphones, the transcript is more accurate. On speakers your microphone also hears everyone else, and Sift marks lines it is unsure about.

## Where things are kept

| What | Where |
| --- | --- |
| Notes and transcripts | `~/Sift/`, one folder per meeting. Pick another in Settings, which can move your meetings too |
| Recordings and unfinished work | `~/Library/Application Support/Sift/`, with audio deleted after 7 days unless you choose otherwise |

Audio never leaves your Mac. The transcript is sent to Claude through your own Claude Code login, and Sift asks your Google Calendar connector in Claude for the meeting's title and attendees.

## Settings

Choose **Settings…** in Sift's menu, or press ⌘, in any Sift window. You can change the notes folder, your name, which Claude model writes the notes, the calendar lookup, how long audio is kept, and whether Sift opens at login or shows in the Dock and app switcher. **Run Setup Again…** is there too. Changes apply right away.

If you prefer a file, most of these are also in `~/Library/Application Support/Sift/config.toml`. Sift keeps your comments when it changes a setting, and reads your own edits the next time it opens:

```toml
notes_dir = "~/Sift"
owner_name = "Your Name"
notes_model = "opus"
use_calendar = true
audio_retention_days = 7
claude_path = ""   # empty to find it automatically
```

## Develop

`core/` is the Rust core: call detection, transcripts, notes and files. `app/` is the Swift app: audio, speech and windows.

```sh
cargo test
scripts/build-core.sh                         # after changing core/
swift test --package-path app --disable-keychain
SIFT_E2E=1 swift test --package-path app --disable-keychain   # real speech models and Claude
```

Set `SIFT_DATA_DIR` to run the app against a different data folder.
