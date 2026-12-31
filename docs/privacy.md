# Privacy

| | Stays on your Mac | Sent to Claude or ChatGPT, whichever you choose | Sent to Sift's web app |
| --- | --- | --- | --- |
| **Audio** | Always. Deleted 7 days after it is transcribed, or when you choose | Never | Never |
| **Transcript** | Saved with your notes | Yes, to work out who is talking during the call, to write or change the notes, and to answer your questions | Only if you turn on sync, and encrypted first |
| **Who is in a Zoom call, and who is unmuted** | Read only if you allow it. Deleted with the recording | Only the names, with the guests and in the transcript | Only as names in a synced meeting, encrypted |
| **Your own typed notes** | Saved with your notes | Yes, to write the notes and answer your questions | Only if you turn on sync, and encrypted first |
| **Finished notes** | Saved as files | When you ask for a change or tags, or ask a question | Only if you turn on sync, and encrypted first |
| **Meetings read by an app you [connect](connecting-apps.md)** | Nothing is connected until you do it | Notes and transcripts the app reads, sent to whichever service it uses | Never |

Sift uses your own Claude or ChatGPT account, so what goes to them never passes through us. If Claude writes your notes and Google Calendar is connected to your Claude account, Sift also asks Claude for the event's title, location and guests, and saves the guests' names and email addresses with the notes. For a guest whose name isn't in the calendar, Sift asks Claude to look up the address in Google Drive, if that is connected too. It uses only the name of the account that owns a shared file, though the search also returns that file's details, such as its title, to Claude. In Zoom, if you allow Sift to read names, it also matches the names on screen to your guests' addresses. The names it learns, and any you type, stay on your Mac in `names.json`. You can turn the lookups off in Settings.

**Sync is off until you turn it on.** Without it, Sift sends nothing to us and needs no account. With it, each meeting's notes, transcript, typed notes and details (title, time, guests with the names Sift knows, tags) are encrypted on your Mac with a key that your passphrase unlocks, and only then sent. The web app keeps them encrypted and opens them in your browser, so we cannot read them and cannot reset your passphrase. What we can see is your email address, how many meetings you have synced, how large each one is and when it changed. Moving a meeting to the Trash in Sift deletes it from the web too. Turning sync off stops sending. What is already on the web stays until you delete it there, which you can do at any time and which removes everything at once. [How sync works](web-sync.md).

**Connecting an AI app on the web** also lets our server read your notes. If you add Sift as a connector in Claude or ChatGPT and approve it with your passphrase, Sift's server can open your synced notes to pass them to that app while it stays connected, and the app's maker sees what it reads. Nothing is connected until you do it, and you can disconnect an app at any time from your account on the web. The MCP server built into Sift on your Mac needs none of this.

**A public link** is a separate copy with only the sections you pick. Unlike the notes you sync, that copy is not encrypted: anyone with the link can read it without signing in, including AI assistants, and so can we. Search engines are asked not to list it. Nothing is shared until you create a link. Revoking the link deletes the copy. Anyone who already saved it keeps what they saved.

**During a call,** Sift tells voices apart on your Mac. While the live transcript is open and someone in it has no name yet, Sift sends the transcript so far, with the guests' names, to Claude or ChatGPT at most once a minute. If you then discard the recording, that part has already been sent. Hide the live transcript to keep everything on your Mac until the call ends.

To look for new versions, Sift downloads a small file from GitHub once a day. GitHub sees your IP address and which version of Sift you have, and nothing about your meetings. You can turn this off in Settings.

**Reporting a problem** sends nothing by itself. **Report a Problem…** opens a page on GitHub in your browser with the report filled in: your version of Sift and macOS, the kind of problem Sift ran into, and, after a crash, where in Sift's code it happened. The message Sift showed you is left out, because it can name a file or a meeting, so nothing from your meetings goes in. To find a crash, Sift reads the reports macOS keeps about it in `~/Library/Logs/DiagnosticReports`. Nothing leaves your Mac until you submit the page, and what you submit is public.

**Ask before you record.** Sift does not tell the other people on the call that it is recording, and some places require everyone's consent.
