# What's new in Sift

## 0.1.13

- **See a meeting at a glance.** Notes open with a bigger title, then when the call was, how long it lasted and which app it was on. Older meetings show about how long they were, going by the transcript.
- **Faces in the crowd.** Everyone in the meeting has a colored circle with their initials. Click the circles to see who was there.
- **⌘K now searches.** Press it anywhere in Sift to find a meeting. ⌘F still searches in the meetings window. To ask Claude or ChatGPT to change your notes, press ⇧⌘K instead.
- **Tidier tags.** Point at a tag to remove it, and press + to add another.
- **One typeface.** Your notes, transcripts and the rest of Sift now use the same lettering as its name.

## 0.1.12

- **Know that it copied.** The Copy button turns into a checkmark for a moment when your notes or transcript are on the clipboard. It does the same when you press ⇧⌘C.

## 0.1.11

- **The Trash keeps up with your Mac.** If you empty the Trash in Finder while you're looking at Sift's, the meetings disappear from Sift too. Once the last one is gone, Sift goes back to your meetings instead of staying on an empty screen.

## 0.1.10

- **Tell recent meetings apart.** Sift's menu now shows the day under each recent meeting, which helps when you have the same meeting every day.
- **Long calls count in hours.** The timer in the menu bar shows "1h 5m" instead of "65m".

## 0.1.9

- **Just people's names.** Sift now leaves out what people add to their name, such as a company, pronouns, job title, degree or emoji, and turns "Shah, Priya (she/her) | Acme" into "Priya Shah". Guests in past meetings are tidied up too. Transcripts you already have stay as they are.

## 0.1.8

- **Report a problem.** If Sift quits unexpectedly or something goes wrong, choose **Report a Problem…** in Sift's menu. It opens a report on GitHub for you to read and send. The report says what kind of problem it was and which version you have, and nothing from your meetings.
- **Fewer ways to quit by surprise.** Sift could quit while a headset was connecting, and one failed answer from Claude could stop notes until you reopened it.
- **Long titles in any language.** A meeting with a long title in Chinese, Japanese or Korean no longer loses its notes.

## 0.1.7

- **Pick up where you left off.** If Sift ever quits in the middle of a call, open it again. It notices you're still on the call and carries on with the same recording, with everything you typed.
- **Know when something isn't being recorded.** Sift now tells you if your Mac runs out of space, or if it loses the microphone or the sound of the call. It keeps trying to get them back.
- **Bluetooth headsets behave.** Recording with a headset's microphone no longer starts over again and again, which could cut out the call.
- **The live transcript says when it stops.** Your recording carries on without it.

## 0.1.6

- **People have their full names.** Google Calendar often gives only an email address, so guests showed up as "Pshah". If Google Drive is connected to your Claude account, Sift now looks up their names there, for past meetings too. In Zoom, it can also use the names on screen.
- **Fix a name once.** Click the pencil beside someone's name, and it changes in every meeting they were in.
- **Find every meeting with someone.** Type a name in the search field and choose the person, or type `@`. For everyone at a company, try `@acme.com`.

## 0.1.5

- **Open a call while its notes are being written.** Click it in the sidebar to see how it's going, and the notes open there when they're ready.
- **Small touches.** The pointer changes to a hand over a checkbox, and the selected meeting no longer has blue corners.

## 0.1.4

- **See who's talking, during the call.** The live transcript now tells people apart and names them as soon as it can, instead of calling everyone "Them". In Zoom, allow Sift to use Zoom's names for the best results. In Meet and other apps, it works names out from the conversation and your calendar. To do that, Sift now sends the transcript to Claude or ChatGPT during the call while someone has no name. Hide the live transcript if you'd rather it waited until the end.
- **The live transcript keeps up.** It stays at the newest line until you scroll up.
- **Sift no longer quits in the middle of a call.** This could happen while the live transcript was open. If it happened to you, open Sift again and it will write notes from what it recorded.
- **A hundred calls is a lot.** Sift has something to say when you get there.

## 0.1.3

Sift now keeps itself up to date.

- **Updates come to you.** Sift checks once a day and shows you what's new before you install anything. You can also choose **Check for Updates…** in Sift's menu whenever you like.
- **Your calls come first.** Sift won't bring up an update while you're on a call, and it won't restart until your recording is finished and the notes are written.
- **Prefer not to be asked?** Turn on **Install updates automatically** in Settings → General. You can turn the daily check off there too.

If you have an earlier version, install this one by hand. After that, Sift takes care of it.

## 0.1.2

- **Dark mode looks the way it was meant to.** The library is now charcoal throughout. Before, the sidebar was navy and the notes beside it were a mismatched gray.

## 0.1.1

A new look for your library, faster notes, and fixes for privacy and recording.

**New**

- **A library with its own style.** Meetings have a colorful sidebar and clearer titles, and a yellow dot marks the ones with action items you haven't checked off.
- **Light or dark, your choice.** Pick one in Settings → General, or let Sift follow your Mac.
- **A Trash you can look through.** Choose **Trash** in the sidebar to put a deleted meeting back, even after reopening Sift, or to delete it for good.
- **See that Sift is listening.** The dots in the menu bar icon move from time to time while Sift is recording.

**Better**

- **Notes arrive sooner.** Sift looks up the calendar event while it transcribes the call, not afterward.
- **Large libraries feel quick.** Browsing and searching hundreds of meetings is much faster.
- **Links ask first.** A link or Raycast command that starts a recording now waits for you to confirm, so a web page can't start one by itself.

**Fixed**

- Browser calls where you mostly listen are recorded to the end. They used to stop after 10 minutes with your microphone off.
- A recording you start just before Sift notices the call now stops when the call does.
- Sift no longer crashes if Claude or ChatGPT stops unexpectedly.
- Other accounts on your Mac can no longer read the meeting folders Sift creates.
- Links in answers about your meetings always show the full address they go to.

## 0.1.0

The first release of Sift. It notices when you're on a call, asks before it records, and writes your notes when the call ends. The audio never leaves your Mac.
