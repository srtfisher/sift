<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/sift-dark.svg">
    <img src="docs/images/sift-light.svg" alt="Sift" height="80">
  </picture>
</h1>

**Notes from every call, kept on your Mac.** Sift notices when you join a call and asks whether to take notes. When you hang up, it transcribes the call on your Mac, has Claude or ChatGPT write the notes, and saves them as plain files that belong to you.

No bot joins the call, and the audio never leaves your Mac.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/library-dark.png">
  <img src="docs/images/library-light.png" alt="Sift's library: past meetings on the left, and one meeting's notes with action items, decisions and tags.">
</picture>

## How it works

**1. Join a call.** Sift lives in the menu bar and stays out of the way until you join a call on Zoom, Slack, Teams or FaceTime, or on a meeting page in Chrome, Safari, Arc, Edge or Brave. Nothing is recorded until you choose **Start Sift**. Ignore the question and it shrinks into the corner.

<img src="docs/images/panel.png" width="345" alt="A small panel that says: You're in a call on Zoom. Want Sift to take notes? The buttons are Start Sift and Not Now.">

**2. Jot down what matters, or don't.** Open the notepad during the call and type a few words. Sift builds the notes around them and fills in the rest from what was said. A live transcript runs alongside.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/live-dark.png">
  <img src="docs/images/live-light.png" alt="A call in progress: a notepad with three short notes, beside a live transcript.">
</picture>

**3. Hang up.** The notes are ready within a few minutes, sooner for a short call: your action items first, then decisions, takeaways, what everyone else agreed to do, and open questions.

## What you can do with your notes

- **Edit them** by typing, or press ⌘K and say what to change, such as "shorter, and move the budget item to Priya". You can undo each change.
- **Shape them.** Sift follows the template that fits the call, such as a one-on-one, a client call or an interview. Change the templates or add your own in Settings, or use the **Rewrite Notes** button to try another one.
- **Find them.** Search covers notes, transcripts and people. Sift adds tags and reuses the ones you have. Click a tag, or type `#` in the search field, to filter.
- **See who was there.** Click the people under a meeting's title to see everyone, grouped by organization. Choose someone for their email, the other meetings you've had with them, and a shortcut to ask what you've discussed.
- **Use them anywhere.** Every meeting is a folder of Markdown files that opens in Obsidian or any text editor. Changes you make there show up in Sift.
- **Ask about them in Claude or ChatGPT.** Their apps can search and read your meetings while you work on something else. See [Use your meetings in other apps](#use-your-meetings-in-other-apps).
- **Delete them.** Meetings go to the Trash, with Undo. Choose **Trash** in the sidebar to see them and put them back. **Delete Immediately** is in the right-click menu. Both also remove the recording.
- **Use the keyboard.** ⌘F searches, ⌘K asks for a change to the notes, ⇧⌘A asks your meetings, and ⇧⌘R starts or stops recording. The rest are in the **Meeting** menu.
- **Run Sift from Raycast.** Start and stop Sift, or open your notes, without leaving the keyboard. Setup offers to add the commands if you have Raycast 2, and so does Settings.

### Ask your meetings

Choose **Ask Your Meetings** and type a question, such as "What did I promise Priya?" or "When did the launch move, and why?" Sift answers from your notes and transcripts, links the meetings it used, and says so when the answer isn't there. You can ask follow-up questions.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/ask-dark.png">
  <img src="docs/images/ask-light.png" alt="A question about past meetings, with a short answer and links to the two meetings it came from.">
</picture>

## Privacy

| | Stays on your Mac | Sent to Claude or ChatGPT, whichever you choose |
| --- | --- | --- |
| **Audio** | Always. Deleted 7 days after it is transcribed, or when you choose | Never |
| **Transcript** | Saved with your notes | Yes, to write or change the notes, and to answer your questions |
| **Your own typed notes** | Saved with your notes | Yes, to write the notes and answer your questions |
| **Finished notes** | Saved as files | When you ask for a change or tags, or ask a question |
| **Meetings read by an app you [connect](#use-your-meetings-in-other-apps)** | Nothing is connected until you do it | Notes and transcripts the app reads, sent to whichever service it uses |

Sift uses your own Claude or ChatGPT account and has no server of its own. If Claude writes your notes and Google Calendar is connected to your Claude account, Sift also asks Claude for the event's title, location and guests, and saves the guests' names and email addresses with the notes. You can turn that off in Settings.

**Ask before you record.** Sift does not tell the other people on the call that it is recording, and some places require everyone's consent.

## Compared with Granola

Sift is inspired by [Granola](https://www.granola.ai) and works in much the same way, but runs on your own Mac.

| | Sift | Granola |
| --- | --- | --- |
| Bot in the call | No | No |
| Transcription | On your Mac | [In the cloud](https://www.granola.ai/security) |
| Audio | Kept on your Mac for 7 days by default | [Not stored on macOS and Windows](https://www.granola.ai/security) |
| Notes and transcripts | Files on your Mac | [Their cloud, in the US](https://www.granola.ai/security) |
| Written by | Claude or ChatGPT, with your own account | Granola's service |
| Price | Free, with your own Claude or ChatGPT plan | [Free with limited history, or from $14 per person a month](https://www.granola.ai/pricing) |
| Works on | Macs with Apple silicon | [Mac, Windows, iPhone and Android](https://docs.granola.ai/help-center/taking-notes/transcription) |
| Questions across meetings | Yes | [Yes](https://www.granola.ai/pricing) |
| Note templates | Yes | [Yes](https://www.granola.ai/pricing) |
| Sharing, team folders | Not yet | [Yes](https://www.granola.ai/pricing) |

Granola's details were checked in December 2026.

## Install

You need a Mac with Apple silicon, macOS 26 or later, and either a paid Claude plan or a ChatGPT account (paid plans allow more).

**[Download Sift](https://github.com/srtfisher/sift/releases/latest/download/Sift.dmg)**, open the file, and drag Sift to Applications. To update, download it again and replace the old copy.

Or install it with [Homebrew](https://brew.sh):

```sh
brew install --cask srtfisher/sift/sift
```

To update, run `brew upgrade --cask srtfisher/sift/sift`.

To try changes before they are released, download **Latest from main** from the [releases page](https://github.com/srtfisher/sift/releases) when there is one. **Settings… → General** shows which version you have.

When you open Sift, it walks you through the rest: the microphone, call audio, the speech model, and Claude or ChatGPT, which it can install and help you sign in to. You can skip any step and come back to it in Settings.

<details>
<summary>Build it yourself</summary>

1. Install [Xcode](https://apps.apple.com/app/xcode/id497799835) from the App Store, open it once, and accept its terms.
2. Install Rust by following the one step on [rustup.rs](https://rustup.rs).
3. Download this project, open Terminal in its folder, and run:

   ```sh
   scripts/build-app.sh --install
   ```

</details>

## Use your meetings in other apps

Sift includes an [MCP](https://modelcontextprotocol.io) server, which lets Claude, ChatGPT, Codex and other AI apps find and read your past meetings. It is off until you connect an app.

Setup offers to connect Claude Desktop, Claude Code, and ChatGPT and Codex for you, and so does **Settings… → Use your meetings in other apps**. Quit Claude Desktop or ChatGPT and open it again afterward. The ChatGPT app and Codex share one connection; ChatGPT on the web can't reach your Mac. You can also connect Claude Code from Terminal:

```sh
claude mcp add --scope user sift -- /Applications/Sift.app/Contents/MacOS/sift-mcp
```

For ChatGPT and Codex:

```sh
codex mcp add sift -- /Applications/Sift.app/Contents/MacOS/sift-mcp
```

To disconnect, run `claude mcp remove --scope user sift` or `codex mcp remove sift`, or in Claude Desktop choose **Settings → Developer → Edit Config** and delete the `sift` entry. If Claude Desktop ever loses the connection, connect it again the same way.

Once connected, ask things like "what did we decide about the launch last week?"

The server only reads. It can search meetings, read notes and transcripts, and list tags, but not change, delete or record anything. It runs on your Mac, and Sift doesn't need to be open. What the app reads goes to the service behind it, so add it only to apps you trust with your meetings. A transcript holds other people's words, and the app may have tools of its own, so check what it wants to do before you approve it. If your notes are in Documents, Desktop or iCloud, macOS may ask whether that app can open them.

## If something isn't right

- **Sift didn't notice a call in my browser.** Turn your microphone on in the call, since that is what Sift looks for. Then check that Sift may read that browser: System Settings → Privacy & Security → Automation.
- **Only my side is in the transcript.** Choose **Settings… → Run Setup Again…** and repeat the call audio test. macOS gives apps silence, not an error, when that permission is off.
- **Other people's words appear as mine.** On speakers, your microphone hears them too. Sift drops lines that repeat what they said and marks the ones it is unsure about. Headphones avoid the problem.
- **Music is in the transcript.** Sift hears everything your Mac plays during a call.
- **I was muted, but Sift heard me.** Muting in Zoom or Meet doesn't mute your microphone for other apps.
- **The notes didn't arrive.** The recording is safe. If you were offline, Sift writes them when you're back. Otherwise it keeps trying every few minutes, and you can open Sift to see what went wrong or choose **Try Again**.
- **macOS asks for permissions after every update.** This happens when you build Sift yourself without a signing certificate. In Xcode, add your Apple Account under Settings → Accounts and create an Apple Development certificate, then install again.

## Settings

Choose **Settings…** in Sift's menu, or press ⌘, in any Sift window, to change where notes are kept, whether Claude or ChatGPT writes them and with which model, how long audio is kept, and whether Sift opens at login or shows in the Dock.

<details>
<summary>Prefer a file?</summary>

Most settings are also in `~/Library/Application Support/Sift/config.toml`. Sift keeps your comments when it changes a setting, and reads your own edits the next time it opens.

```toml
notes_dir = "~/Sift"
owner_name = "Your Name"
provider = "claude"   # or "openai"
notes_model = "opus"  # the Claude model
openai_model = ""     # empty for OpenAI's latest
use_calendar = true
audio_retention_days = 7
claude_path = ""      # empty to find it automatically
codex_path = ""
```

</details>

## Under the hood

| | |
| --- | --- |
| `core/` | Rust: noticing calls, transcripts, notes, search and files |
| `app/` | Swift: recording, speech and the windows |
| `mcp/` | Rust: the read-only MCP server |
| `raycast/` | The Raycast extension, whose commands open `sift://` links |
| `site/` | The website: plain HTML, CSS and JavaScript, with no build step |
| `docs/` | The design and the reasons behind it |

Speech is recognized by Apple's on-device model, and speakers are told apart by [FluidAudio](https://github.com/FluidInference/FluidAudio). Claude runs through [Claude Code](https://claude.com/claude-code). When Sift has it read a transcript it has no tools, so nothing said on a call can make it do anything but write. ChatGPT runs through [Codex](https://github.com/openai/codex), which can't give up every tool, so Sift turns off the shell, web search and anything else it can, and runs the rest in a read-only sandbox. Sift signs in to Codex separately, which keeps your own Codex instructions out of your notes.

```sh
cargo test
scripts/build-core.sh                         # after changing core/
swift test --package-path app --disable-keychain
SIFT_E2E=1 swift test --package-path app --disable-keychain   # real speech models and Claude
```

Set `SIFT_DATA_DIR` to run the app with a separate data folder. Read the [design](docs/superpowers/specs/2026-12-22-meeting-assistant-design.md) before making larger changes.

## License

Sift is released under the [MIT License](LICENSE).
