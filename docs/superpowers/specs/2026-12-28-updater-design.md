# Keeping Sift up to date

Sift had no way to tell people about a new version, so they had to download it again or use Homebrew. It should check by itself, as CleanShot X does, and say what changed in words people understand.

## Approaches

- **Sparkle (chosen).** The standard updater for Mac apps outside the App Store. It checks signatures, replaces the app and shows the release notes.
- **Our own updater.** Full control of the look, but we would own the code that decides what is safe to install.
- **Only link to new versions.** Little to build, but people would still replace the app by hand.

## Design

- **Check for Updates…** is in the app menu, the menu bar menu and Settings. Sift checks daily. Installing without asking is off until someone turns it on.
- During a call, a scheduled update only appears in Sift's menu. If someone installs an update while Sift is recording or writing notes, the restart waits.
- The feed, `appcast.xml`, is attached to each GitHub release, so there is no server. Builds are compared by build number, so a build from `main` moves to the next release.
- The Release workflow signs updates with OpenSSL in the publish job, where no dependency's code runs.
- Only builds from GitHub have a feed. Copies built by hand never update themselves.
- `CHANGELOG.md` is written by hand, and is the source of the notes in the update window and on GitHub. The window also shows the four versions before the new one, for people who skipped some.
- The Homebrew cask gets `auto_updates true` with the first release that has the updater.

## Not included

A beta channel, delta updates, a signed feed, and a custom update window.
