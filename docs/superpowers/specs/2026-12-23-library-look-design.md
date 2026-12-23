# Sift's look inside the app

Approved in conversation on December 23, 2026. Mockups: https://claude.ai/artifact/93vamr9ddvAb7ciwiQpe9p (private to the owner), page "Chosen design".

## What and why

The library window works but looks like any Mac app. It should feel like Sift while staying a Mac app: standard controls in their usual places, the system font for everything you read, and the site's idea of scattered dots becoming a single stream.

## Approaches

- **Stream, with butter tags (chosen).** The S sits above the meetings and a ribbon runs down from it with a dot for each one. The dots carry meaning, so the brand does a job.
- **Enamel.** Brand colors on the sidebar, selection and tags. Simplest, but only a recolor. Its butter tags are kept.
- **Confetti.** A colored header with dots on every meeting. Too much for a window that is open all day. Its dots are kept for one moment, below.

## Decisions

The owner asked for:

- **Stream plus butter tags,** in light and dark.
- **Appearance in Settings:** System, Light or Dark, starting on System.
- **A subtle confetti moment** when a meeting is over and its notes are in.

Proposed here, and approved with the rest:

- **Sidebar.** The selected meeting's dot is tomato. A butter dot means unchecked tasks remain under "Your action items". Other dots are plain. VoiceOver reads the open items, because color alone can't carry that. The selected row is white in light and slate in dark instead of the system's blue.
- **Notes.** The meeting title uses Bricolage Grotesque, which ships in the app with its license. Task circles are butter when open and tomato with a checkmark when done.
- **Appearance** is a menu at the top of the General section. It covers every Sift window and the floating panel, and is stored on this Mac like the Dock setting. The menu bar icon keeps following the menu bar.
- **Notes are in.** About 22 small dots fall in the empty space beside the title, line up under the tags and slide into the sidebar, where the meeting's dot appears. It takes about 2.5 seconds, never blocks a click and makes no sound.
- **When it plays.** Once per meeting, when newly written notes first open. If the window is closed or showing something else, it waits until those notes are opened, or until Sift quits. Rewrites and edits don't play it.
- **The floating panel** gets a smaller version: four dots line up under the S on "Your notes are ready."
- **Reduce Motion** skips the dots. The notes simply appear.

## What it touches

- `core`: whether a meeting has open action items, on `ArchivedMeeting`.
- `LibraryView`, `TagBar`, `MarkdownEditor`: the dots, tags, title and task circles.
- `LibraryModel`, `Panel`: when the moment plays.
- `SettingsView`, `AppModel`: Appearance.
- `docs/images` and the site's screenshots, once the app looks like this.

The ribbon was tried first and left out. macOS clips each sidebar row and leaves gaps between days, so it broke into blocks. The dots stay, and the sidebar has an enamel tint in light and navy in dark, which the mockups showed.

## Not included

A new look for Ask, the live notepad or setup, and changes to the logo.
