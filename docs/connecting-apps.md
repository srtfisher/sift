# Use your meetings in other apps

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
