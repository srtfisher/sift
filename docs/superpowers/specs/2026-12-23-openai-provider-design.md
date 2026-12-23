# ChatGPT as an alternative to Claude

Approved in conversation on December 23, 2026.

## What and why

The owner picks who writes their notes, tags, edits and answers: Claude or ChatGPT. Setup asks, and Settings can change it. Setup also offers to connect past meetings to the ChatGPT app and Codex, as it does for Claude's apps. Speech is still recognized on the Mac, so audio goes to neither.

## Approaches

- **Codex, OpenAI's command (chosen).** Sign in with a ChatGPT account and nothing to paste. It mirrors how Sift runs Claude Code.
- **OpenAI's API with a key.** The model would have no tools at all, but people would have to create a key, pay per use, and Sift would need its own networking and Keychain code.

## Decisions

- **Isolation.** Codex can't be told to have no tools. Sift turns off the shell, web search, images, apps, plugins and agents where Codex allows it, never approves anything, and uses the read-only sandbox. Tested with Codex 0.172: asked outright to, the model could not read a file outside its input, write one, run a command or reach the network. What is left can only try to patch files, which the sandbox refuses.
- **A Codex home of Sift's own,** in `codex/` in Sift's data folder. Codex always loads `AGENTS.md`, skills and memories from its home, and the owner's personal instructions must not shape meeting notes. The cost is one sign-in for Sift, even if Codex is already signed in.
- **Connecting meetings uses the owner's normal Codex settings.** The ChatGPT app, Codex and its editor extensions share one list of MCP servers, so one connection covers them all. ChatGPT on the web can't reach a server on the Mac.
- **The `codex` inside the ChatGPT app is used** when there is no other, so nothing has to be installed.
- **`codex mcp add` replaces a server without asking,** so Sift looks first and leaves anyone else's `sift` server alone.
- **The model is Codex's default** unless the owner picks one, because OpenAI's model names change often. Each provider keeps its own choice.
- **Calendar lookup stays with Claude.** It relies on a claude.ai connector. With ChatGPT chosen, Sift does not ask Claude behind the owner's back; the lookup is skipped and Settings says so.
- Existing owners stay on Claude.

## Not included

OpenAI speech-to-text, API keys, and calendar lookup through ChatGPT.
