# The configuration file

Most settings are also in `~/Library/Application Support/Sift/config.toml`. Sift keeps your comments when it changes a setting, and reads your own edits the next time it opens.

```toml
notes_dir = "~/Sift"
owner_name = "Your Name"
provider = "claude"   # or "openai"
notes_model = "opus"  # the Claude model
openai_model = ""     # empty for OpenAI's latest
use_calendar = true
audio_retention_days = 7
claude_path = ""      # empty to find it automatically
codex_path = ""
```
