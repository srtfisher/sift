# If something isn't right

- **Sift didn't notice a call in my browser.** Turn your microphone on in the call, since that is what Sift looks for. Then check that Sift may read that browser: System Settings → Privacy & Security → Automation.
- **Only my side is in the transcript.** Choose **Settings… → Run Setup Again…** and repeat the call audio test. macOS gives apps silence, not an error, when that permission is off.
- **Other people's words appear as mine.** On speakers, your microphone hears them too. Sift drops lines that repeat what they said and marks the ones it is unsure about. Headphones avoid the problem.
- **Music is in the transcript.** Sift hears everything your Mac plays during a call.
- **I was muted, but Sift heard me.** Muting in Zoom or Meet doesn't mute your microphone for other apps.
- **The notes didn't arrive.** The recording is safe. If you were offline, Sift writes them when you're back. Otherwise it keeps trying every few minutes, and you can open Sift to see what went wrong or choose **Try Again**.
- **macOS asks for permissions after every update.** This happens when you build Sift yourself without a signing certificate. In Xcode, add your Apple Account under Settings → Accounts and create an Apple Development certificate, then install again.
