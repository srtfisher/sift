//! Runs OpenAI's installed `codex` command and returns its schema-checked answer.

use crate::assistant::{Access, Assistant, AssistantStatus, Request};
use crate::error::{PathContext, Result, SiftError};
use crate::tool::{Finished, Tool, quoted};
use serde_json::Value;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Duration;

// OpenAI's documented installer, downloaded whole so a dropped connection cannot run half of it.
const INSTALLER: &str = r#"script=$(curl -fsSL https://chatgpt.com/codex/install.sh) && CODEX_NON_INTERACTIVE=1 exec sh -c "$script""#;
const INSIDE_CHATGPT: &str = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex";
const INSTALL_TIMEOUT: Duration = Duration::from_secs(3600);
const STATUS_TIMEOUT: Duration = Duration::from_secs(20);
const NOT_CONNECTED: &str = "ChatGPT wasn't connected.";
const SIGNED_OUT: &str = "ChatGPT is signed out. Open Sift's settings to sign in, then try again.";

/// Codex has no single switch for "no tools", so each is turned off by name. A name Codex no longer
/// knows is ignored. The read-only sandbox refuses what is left.
const FEATURES_OFF: [&str; 18] = [
    "apps",
    "browser_use",
    "browser_use_external",
    "computer_use",
    "goals",
    "hooks",
    "image_generation",
    "in_app_browser",
    "memories",
    "multi_agent",
    "plugins",
    "shell_snapshot",
    "shell_tool",
    "skill_search",
    "sleep_tool",
    "tool_suggest",
    "unified_exec",
    "view_image",
];
const SETTINGS: [&str; 8] = [
    "approval_policy=\"never\"",
    "web_search=\"disabled\"",
    "project_doc_max_bytes=0",
    "skills.include_instructions=false",
    "include_permissions_instructions=false",
    "include_apps_instructions=false",
    "include_collaboration_mode_instructions=false",
    "include_environment_context=false",
];

pub struct Codex {
    tool: Tool,
    /// Sift's own Codex home. Codex adds the `AGENTS.md`, skills and memories in its home to every
    /// request, and the owner's do not belong in meeting notes.
    home: PathBuf,
}

impl Codex {
    pub fn new(configured: Option<PathBuf>, work_dir: &Path, timeout: Duration) -> Self {
        Self {
            tool: Tool::new(("Codex", "codex", INSIDE_CHATGPT), configured, work_dir, timeout),
            home: work_dir.join("codex"),
        }
    }

    fn command(&self) -> Result<Command> {
        std::fs::create_dir_all(&self.home).at("create", &self.home)?;
        let mut command = Command::new(self.tool.locate()?);
        command.env("CODEX_HOME", &self.home);
        Ok(command)
    }

    fn install_with(&self, script: &str) -> Result<()> {
        let mut command = Command::new("/bin/bash");
        self.tool
            .execute(command.args(["-c", script]), "", INSTALL_TIMEOUT)?
            .succeeded("Codex wasn't installed. Check your internet connection and try again.")
    }

    /// Changes the owner's own Codex settings, which the ChatGPT app shares.
    fn mcp(&self, args: &[&str]) -> Result<Finished> {
        let mut command = Command::new(self.tool.locate()?);
        self.tool.execute(command.arg("mcp").args(args), "", STATUS_TIMEOUT)
    }

    /// The server named sift, if there is one. Its command is empty when it is a web address.
    fn connected_server(&self) -> Result<Option<String>> {
        let done = self.mcp(&["get", "sift", "--json"])?;
        if let Ok(server) = serde_json::from_str::<Value>(done.out.trim()) {
            return Ok(Some(
                server["transport"]["command"].as_str().unwrap_or_default().to_owned(),
            ));
        }
        // Anything else could hide a server that `codex mcp add` would replace.
        if done.err.contains("No MCP server named") {
            return Ok(None);
        }
        Err(SiftError::Assistant(
            "Sift couldn't tell which servers Codex already has. Codex may need an update.".into(),
        ))
    }
}

impl Assistant for Codex {
    fn name(&self) -> &'static str {
        "ChatGPT"
    }

    fn answer(&self, request: &Request) -> Result<Value> {
        if let Access::Connector(_) = request.access {
            return Err(SiftError::Assistant("ChatGPT can't use Claude's connectors.".into()));
        }
        let mut command = self.command()?;
        let schema = SchemaFile::new(&self.home, &request.schema)?;
        command
            .args(["exec", "--ephemeral", "--ignore-user-config", "--ignore-rules"])
            .args(["--skip-git-repo-check", "--sandbox", "read-only", "--json"])
            .arg("--output-schema")
            .arg(&schema.0);
        for setting in SETTINGS {
            command.args(["-c", setting]);
        }
        for feature in FEATURES_OFF {
            command.args(["-c", &format!("features.{feature}=false")]);
        }
        let system = toml_edit::Value::from(request.system);
        command.args(["-c", &format!("instructions={system}")]);
        if !request.model.is_empty() {
            command.args(["--model", request.model]);
        }
        let done =
            self.tool.execute(command.arg(request.prompt), request.input, self.tool.timeout)?;
        match done.status {
            None => Err(SiftError::Assistant("ChatGPT took too long to answer.".into())),
            Some(status) => parse(&done.out, status.success(), &done.err),
        }
    }

    fn status(&self) -> Result<AssistantStatus> {
        if self.tool.find()?.is_none() {
            return Ok(AssistantStatus::NotInstalled);
        }
        let done =
            self.tool.execute(self.command()?.args(["login", "status"]), "", STATUS_TIMEOUT)?;
        if done.status.is_some_and(|status| status.success()) {
            Ok(AssistantStatus::Ready)
        } else if format!("{}{}", done.out, done.err).contains("Not logged in") {
            Ok(AssistantStatus::SignedOut)
        } else {
            Err(SiftError::Assistant(
                "Sift couldn't tell whether ChatGPT is signed in. Codex may need an update.".into(),
            ))
        }
    }

    fn install(&self) -> Result<()> {
        self.install_with(INSTALLER)
    }

    fn sign_in(&self) -> Result<()> {
        self.tool
            .execute(self.command()?.arg("login"), "", self.tool.timeout)?
            .succeeded("ChatGPT isn't signed in yet. Try again when you're ready.")
    }

    fn sign_in_command(&self) -> Result<String> {
        std::fs::create_dir_all(&self.home).at("create", &self.home)?;
        Ok(format!(
            "CODEX_HOME={} {} login --device-auth",
            quoted(&self.home.to_string_lossy()),
            quoted(&self.tool.locate()?.to_string_lossy())
        ))
    }

    fn is_connected_to(&self, server: &str) -> Result<bool> {
        Ok(self.connected_server()?.as_deref() == Some(server))
    }

    fn connect_to(&self, server: &str) -> Result<()> {
        match self.connected_server()? {
            Some(current) if current == server => return Ok(()),
            // `codex mcp add` replaces a server without asking, so only an old copy of Sift may go.
            Some(current) if !current.ends_with("/sift-mcp") => {
                return Err(SiftError::Assistant(
                    "Codex already has a different server named sift.".into(),
                ));
            }
            _ => {}
        }
        self.mcp(&["add", "sift", "--", server])?.succeeded(NOT_CONNECTED)
    }

    fn is_installed(&self) -> bool {
        self.tool.locate().is_ok()
    }

    fn set_path(&self, configured: Option<PathBuf>) {
        self.tool.set_path(configured);
    }

    fn cancel(&self) {
        self.tool.cancel();
    }
}

/// Codex only reads a schema from a file. This one is deleted when the request ends.
struct SchemaFile(PathBuf);

impl SchemaFile {
    fn new(dir: &Path, schema: &Value) -> Result<Self> {
        static NEXT: AtomicUsize = AtomicUsize::new(0);
        let number = NEXT.fetch_add(1, Ordering::Relaxed);
        let file = Self(dir.join(format!("schema-{}-{number}.json", std::process::id())));
        std::fs::write(&file.0, schema.to_string()).at("write", &file.0)?;
        Ok(file)
    }
}

impl Drop for SchemaFile {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.0);
    }
}

/// Reads the events Codex prints, one JSON object to a line. The last message is the answer.
fn parse(events: &str, succeeded: bool, stderr: &str) -> Result<Value> {
    let mut answer = None;
    let mut problem = None;
    for event in events.lines().filter_map(|line| serde_json::from_str::<Value>(line).ok()) {
        let text = |value: &Value| value.as_str().map(str::to_owned);
        match event["type"].as_str() {
            Some("item.completed") if event["item"]["type"] == "agent_message" => {
                answer = text(&event["item"]["text"]);
            }
            Some("error") => problem = text(&event["message"]),
            Some("turn.failed") => problem = text(&event["error"]["message"]),
            _ => {}
        }
    }
    if succeeded {
        return answer
            .and_then(|answer| serde_json::from_str(&answer).ok())
            .ok_or_else(|| SiftError::Assistant("ChatGPT's answer could not be read.".into()));
    }
    let reason = problem.unwrap_or_else(|| stderr.to_owned());
    let signed_out = ["401 Unauthorized", "sign in again", "log in again"];
    Err(SiftError::Assistant(if signed_out.iter().any(|sign| reason.contains(sign)) {
        SIGNED_OUT.into()
    } else if reason.trim().is_empty() {
        "ChatGPT stopped before answering.".into()
    } else {
        reason.trim().chars().take(300).collect()
    }))
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use serde_json::json;
    use std::os::unix::fs::PermissionsExt;

    /// Writes a stand-in `codex` that saves its arguments, input and home beside itself.
    pub fn fake(dir: &Path, body: &str) -> Codex {
        let path = dir.join("codex-command");
        let script = format!(
            "#!/bin/sh\ncd '{}'\nprintf '%s\\n' \"$@\" > args\nprintf %s \"$CODEX_HOME\" > home\ncat > input\n{body}\n",
            dir.display()
        );
        std::fs::write(&path, script).unwrap();
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
        Codex::new(Some(path), dir, Duration::from_secs(20))
    }

    pub fn answering(dir: &Path, answer: &Value) -> Codex {
        let message = |text: &str| json!({ "type": "item.completed", "item": { "type": "agent_message", "text": text } });
        let events = format!("{}\n{}\n", message("Working on it."), message(&answer.to_string()));
        std::fs::write(dir.join("events"), events).unwrap();
        fake(dir, "cat events")
    }

    fn ask(codex: &Codex, model: &str) -> Result<Value> {
        codex.answer(&Request {
            system: "Say \"hi\".\nBe brief.",
            prompt: "prompt",
            input: "hello",
            schema: json!({}),
            model,
            access: Access::None,
        })
    }

    fn saved(dir: &Path, name: &str) -> String {
        std::fs::read_to_string(dir.join(name)).unwrap()
    }

    #[test]
    fn the_last_message_is_the_answer() {
        let dir = tempfile::tempdir().unwrap();
        let codex = answering(dir.path(), &json!({ "a": 1 }));
        assert_eq!(ask(&codex, "").unwrap(), json!({ "a": 1 }));
        assert_eq!(saved(dir.path(), "input"), "hello");
        assert!(!saved(dir.path(), "args").contains("--model"));
        assert_eq!(std::fs::read_dir(dir.path().join("codex")).unwrap().count(), 0);
        ask(&codex, "gpt-x").unwrap();
        assert!(saved(dir.path(), "args").contains("--model\ngpt-x\n"));
    }

    #[test]
    fn requests_get_no_tools_or_personal_settings() {
        let dir = tempfile::tempdir().unwrap();
        ask(&answering(dir.path(), &json!({})), "").unwrap();
        let args = saved(dir.path(), "args");
        for expected in [
            "--ignore-user-config\n",
            "--sandbox\nread-only\n",
            "approval_policy=\"never\"\n",
            "web_search=\"disabled\"\n",
            "features.shell_tool=false\n",
            "features.view_image=false\n",
        ] {
            assert!(args.contains(expected), "{expected}");
        }
        assert_eq!(saved(dir.path(), "home"), dir.path().join("codex").to_string_lossy());
    }

    #[test]
    fn failures_explain_themselves() {
        let dir = tempfile::tempdir().unwrap();
        let message = |body| ask(&fake(dir.path(), body), "").unwrap_err().to_string();
        let failed = |reason: &str| {
            let event = json!({ "type": "turn.failed", "error": { "message": reason } });
            std::fs::write(dir.path().join("events"), event.to_string()).unwrap();
            message("cat events; exit 1")
        };
        assert_eq!(failed("unexpected status 401 Unauthorized: Missing bearer"), SIGNED_OUT);
        assert_eq!(failed("The 'x' model is not supported."), "The 'x' model is not supported.");
        assert_eq!(message("echo broken >&2; exit 2"), "broken");
        assert!(message("exit 1").contains("stopped before answering"));
        assert!(message("echo not json").contains("could not be read"));
    }

    #[test]
    fn status_tells_signed_out_from_ready() {
        let dir = tempfile::tempdir().unwrap();
        let status = |body| fake(dir.path(), body).status();
        assert_eq!(status("echo Logged in using ChatGPT").unwrap(), AssistantStatus::Ready);
        assert_eq!(status("echo Not logged in >&2; exit 1").unwrap(), AssistantStatus::SignedOut);
        assert!(status("echo unknown command >&2; exit 2").is_err());
        assert!(Codex::new(Some("/nope".into()), dir.path(), STATUS_TIMEOUT).status().is_err());
    }

    #[test]
    fn connects_the_owners_codex_and_replaces_only_an_old_copy_of_sift() {
        let dir = tempfile::tempdir().unwrap();
        let server = "/Applications/My Sift.app/Contents/MacOS/sift-mcp";
        let codex = fake(
            dir.path(),
            r#"case $2 in
                get) [ -s server ] || { echo "Error: No MCP server named 'sift' found." >&2; exit 1; }; echo "{\"transport\":{\"command\":\"$(cat server)\"}}" ;;
                add) printf %s "$5" > server ;;
            esac"#,
        );
        for before in ["", "/old/Sift.app/Contents/MacOS/sift-mcp"] {
            std::fs::write(dir.path().join("server"), before).unwrap();
            assert!(!codex.is_connected_to(server).unwrap());
            codex.connect_to(server).unwrap();
            assert!(codex.is_connected_to(server).unwrap());
        }
        assert_eq!(saved(dir.path(), "home"), std::env::var("CODEX_HOME").unwrap_or_default());
        std::fs::write(dir.path().join("server"), "/usr/local/bin/other").unwrap();
        assert!(codex.connect_to(server).is_err());
        assert_eq!(saved(dir.path(), "server"), "/usr/local/bin/other");
    }

    #[test]
    fn never_connects_when_it_cannot_tell_what_is_there() {
        let dir = tempfile::tempdir().unwrap();
        for get in ["echo broken >&2; exit 2", "echo 'warning: {'"] {
            let codex =
                fake(dir.path(), &format!("case $2 in get) {get} ;; add) : > added ;; esac"));
            assert!(codex.connect_to("/Applications/Sift.app/Contents/MacOS/sift-mcp").is_err());
            assert!(!dir.path().join("added").exists(), "{get}");
        }
    }
}
