# If something isn't right

- **Sift didn't notice a call in my browser.** Turn your microphone on in the call, since that is what Sift looks for. Then check that Sift may read that browser: System Settings → Privacy & Security → Automation.
- **Only my side is in the transcript.** Choose **Settings… → Run Setup Again…** and repeat the call audio test. macOS gives apps silence, not an error, when that permission is off.
- **Other people's words appear as mine.** On speakers, your microphone hears them too. Sift drops lines that repeat what they said and marks the ones it is unsure about. Headphones avoid the problem.
- **The live transcript says "Speaker 2" or "Them".** Sift shows a name once it is sure. In Zoom, choose **Settings… → Use Zoom's names**, and use a view that shows everyone, because Sift can't tell who is talking when someone is out of sight. This works when Zoom is in English and your name there matches your name in Sift. In Meet and other apps, names come from what people say and from your calendar. Sift tells up to four other voices apart during a call. See [how it works](speaker-names.md).
- **Music is in the transcript.** Sift hears everything your Mac plays during a call.
- **I was muted, but Sift heard me.** Muting in Zoom or Meet doesn't mute your microphone for other apps.
- **Sift quit in the middle of a call.** Open it again. If you're still on the call and it's been less than 15 minutes, Sift carries on with the same recording. Otherwise it writes notes from what it recorded.
- **The notes didn't arrive.** The recording is safe. If you were offline, Sift writes them when you're back. Otherwise it keeps trying every few minutes, and you can open Sift to see what went wrong or choose **Try Again**.
- **Something else went wrong.** Choose **Report a Problem…** in Sift's menu. It opens a report on GitHub that you can read, add to and send. See [what it contains](privacy.md).
- **macOS asks for permissions after every update.** This happens when you build Sift yourself without a signing certificate. In Xcode, add your Apple Account under Settings → Accounts and create an Apple Development certificate, then install again.
