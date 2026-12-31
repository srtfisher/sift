<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/sift-dark.svg">
    <img src="docs/images/sift-light.svg" alt="Sift" height="80">
  </picture>
</h1>

> [!NOTE]
> **Sift is still in development.** Expect rough edges and frequent changes. If something breaks, [report a problem](https://github.com/srtfisher/sift/issues).

## Notes from every call, kept on your Mac

Sift asks when you join a call, transcribes it on your Mac, and has Claude or ChatGPT write the notes when you hang up.

**No bot joins the call. The audio never leaves your Mac. It's free, with your own Claude or ChatGPT plan.**

**[Download Sift](https://github.com/srtfisher/sift/releases/latest/download/Sift.dmg)** · [Install with Homebrew](#install) · [Website](https://siftnotes.xyz) · Made only for Macs with Apple silicon (M1 or later), on macOS 26 or later

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/library-dark.png">
  <img src="docs/images/library-light.png" alt="Sift's library: past meetings on the left, and one meeting's notes with action items, decisions and tags.">
</picture>

## Three steps. The second is optional.

### 1. Join a call

Sift waits in the menu bar until you join a call on Zoom, Slack, Teams or FaceTime, or on a meeting page in Chrome, Safari, Arc, Edge or Brave. Nothing is recorded until you choose **Start Sift**.

<img src="docs/images/panel.png" width="345" alt="A small panel that says: You're in a call on Zoom. Want Sift to take notes? The buttons are Start Sift and Not Now.">

### 2. Jot down what matters, or don't

Type a few words during the call while a live transcript runs alongside. Sift builds the notes around them. Didn't type anything? You still get notes.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/live-dark.png">
  <img src="docs/images/live-light.png" alt="A call in progress: a notepad with three short notes, beside a live transcript.">
</picture>

### 3. Hang up

The notes are ready within a few minutes: your action items first, then decisions, takeaways, what everyone else agreed to do, and open questions.

## Ask your meetings anything

"What did I promise Priya?" "When did the launch move, and why?" Sift answers from your notes and transcripts, links the meetings it used, and says so when the answer isn't there.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/ask-dark.png">
  <img src="docs/images/ask-light.png" alt="A question about past meetings, with a short answer and links to the two meetings it came from.">
</picture>

## Notes that work the way you do

- **Change them by asking.** Press ⇧⌘K and say "shorter, and move the budget item to Priya". You can undo it.
- **Fit the kind of call.** One-on-ones, client calls and interviews each get their own template. Edit them or add yours.
- **Find anything.** Search notes, transcripts and people, or filter by the tags Sift adds for you.
- **Remember who was there.** See everyone in a meeting, and the other meetings you've had with them.
- **Open them anywhere.** Every meeting is a folder of Markdown files. Use Obsidian or any text editor.
- **Bring them to Claude and ChatGPT.** Say yes during setup and Sift connects itself to their apps, so you can ask about your meetings there too.
- **Stay on the keyboard.** Shortcuts cover the everyday actions, and Sift adds commands to Raycast.

[See everything Sift can do](docs/using-sift.md)

## The audio never leaves your Mac

**Stays with you.** Your Mac does the transcribing. The recording is deleted after 7 days, or when you choose. Notes and transcripts are saved as files in a folder you pick.

**Goes to Claude or ChatGPT.** The transcript, your notes and anything you typed, so the one you choose can write and change the notes and answer your questions. It goes through your own account, not through us.

**Sync, only if you want it.** Sift works without an account, and nothing is sent to us until you turn sync on. When you do, your notes and transcripts are encrypted on your Mac with a passphrase only you know, then kept on the web so you can read them on your phone and share a link. We can't read anything you don't share. You can delete everything from the web at any time, and you can [host the web app yourself](web/README.md#host-your-own).

[See exactly what is sent, and when](docs/privacy.md)

**Ask before you record.** Sift does not tell the other people on the call that it is recording, and some places require everyone's consent.

## Install

**[Download Sift](https://github.com/srtfisher/sift/releases/latest/download/Sift.dmg)**, open the file, and drag Sift to Applications. Or use [Homebrew](https://brew.sh):

```sh
brew install --cask srtfisher/sift/sift
```

You need a Mac with Apple silicon (Intel Macs won't work), macOS 26 or later, and either a paid Claude plan or a ChatGPT account (paid plans allow more).

When you open Sift, it walks you through the rest: the microphone, call audio, the speech model, and Claude or ChatGPT, which it can install and help you sign in to. You can skip any step and come back to it in Settings.

Sift checks for new versions once a day and shows you [what's new](https://siftnotes.xyz/changelog) before it installs one. If you have version 0.1.2 or earlier, download Sift again and replace the old copy, or run `brew upgrade --cask srtfisher/sift/sift`, one last time. To try changes before they are released, download **Latest from main** from the [releases page](https://github.com/srtfisher/sift/releases) when there is one. **Settings… → General** shows which version you have.

## Learn more

- [Using Sift](docs/using-sift.md): notes, shortcuts and settings
- [Connecting other apps](docs/connecting-apps.md): Claude, ChatGPT and Codex
- [How Sift knows who's talking](docs/speaker-names.md)
- [If something isn't right](docs/troubleshooting.md)
- [Developing Sift](docs/development.md): how it fits together, and building it yourself

## License

Sift is released under the [MIT License](LICENSE).
