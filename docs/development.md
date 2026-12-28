# Developing Sift

| | |
| --- | --- |
| `core/` | Rust: noticing calls, transcripts, notes, search and files |
| `app/` | Swift: recording, speech and the windows |
| `mcp/` | Rust: the read-only MCP server |
| `raycast/` | The Raycast extension, whose commands open `sift://` links |
| `site/` | The website: plain HTML, CSS and JavaScript, with no build step when it deploys. `scripts/build-changelog.mjs` makes its changelog page |
| `CHANGELOG.md` | What people read before they update, also at [siftnotes.xyz/changelog](https://siftnotes.xyz/changelog). See [Releasing](releasing.md) |
| `docs/` | Configuration, development and releasing |

Speech is recognized by Apple's on-device model, and speakers are told apart by [FluidAudio](https://github.com/FluidInference/FluidAudio). Claude runs through [Claude Code](https://claude.com/claude-code). When Sift has it read a transcript it has no tools, so nothing said on a call can make it do anything but write. ChatGPT runs through [Codex](https://github.com/openai/codex), which can't give up every tool, so Sift turns off the shell, web search and anything else it can, and runs the rest in a read-only sandbox. Sift signs in to Codex separately, which keeps your own Codex instructions out of your notes.

```sh
cargo test
scripts/build-core.sh                         # after changing core/
swift test --package-path app --disable-keychain
SIFT_E2E=1 swift test --package-path app --disable-keychain   # real speech models and Claude
```

Set `SIFT_DATA_DIR` to run the app with a separate data folder.

The Mac jobs in GitHub Actions can run on your own Mac instead of GitHub's. See [Running the Mac jobs on your own Mac](mac-runner.md).

## Build it yourself

1. Install [Xcode](https://apps.apple.com/app/xcode/id497799835) from the App Store, open it once, and accept its terms.
2. Install Rust by following the one step on [rustup.rs](https://rustup.rs).
3. Download this project, open Terminal in its folder, and run:

   ```sh
   scripts/build-app.sh --install
   ```
