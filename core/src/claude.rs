//! Runs the installed `claude` command and returns its schema-checked answer.

use crate::assistant::{Access, Assistant, AssistantStatus, Request};
use crate::error::{Result, SiftError};
use crate::tool::{Finished, Tool, quoted};
use serde_json::Value;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::Duration;

// Anthropic's documented installer, downloaded whole so a dropped connection cannot run half of it.
const INSTALLER: &str =
    r#"script=$(curl -fsSL https://claude.ai/install.sh) && exec bash -c "$script""#;
const INSTALL_TIMEOUT: Duration = Duration::from_secs(3600);
const STATUS_TIMEOUT: Duration = Duration::from_secs(20);
const NOT_CONNECTED: &str = "Claude Code wasn't connected.";

pub struct Claude {
    tool: Tool,
}

impl Claude {
    pub fn new(configured: Option<PathBuf>, work_dir: &Path, timeout: Duration) -> Self {
        Self { tool: Tool::new(("Claude", "claude", ""), configured, work_dir, timeout) }
    }

    fn install_with(&self, script: &str) -> Result<()> {
        let mut command = Command::new("/bin/bash");
        self.tool.execute(command.args(["-c", script]), "", INSTALL_TIMEOUT)?.succeeded(
            "Claude Code wasn't installed. Check your internet connection and try again.",
        )
    }

    fn connected_server(&self) -> Result<Option<String>> {
        let done = self.mcp(&["get", "sift"])?;
        let command = done.out.lines().find_map(|line| line.trim().strip_prefix("Command: "));
        Ok(command.map(str::to_owned))
    }

    fn mcp(&self, args: &[&str]) -> Result<Finished> {
        self.tool.execute(
            Command::new(self.tool.locate()?).arg("mcp").args(args),
            "",
            STATUS_TIMEOUT,
        )
    }

    fn run(&self, request: &Request) -> Result<String> {
        let program = self.tool.locate()?;
        // Connector tools are loaded on demand. Without being told, Claude answers as if it had none.
        let system = match request.access {
            Access::None => request.system.to_owned(),
            Access::Connector(tool) => format!(
                "{} The tool you need is deferred: first load it by calling ToolSearch with \"select:{tool}\", then call it.",
                request.system
            ),
        };
        let mut command = Command::new(&program);
        command
            .args(["-p", request.prompt, "--system-prompt", &system])
            .args(["--model", request.model, "--output-format", "json"])
            .args(["--json-schema", &request.schema.to_string()])
            .args(["--no-session-persistence", "--permission-mode", "default"]);
        match request.access {
            Access::None => command.args(["--safe-mode", "--tools", ""]),
            Access::Connector(tool) => command
                .args(["--setting-sources", "", "--tools", "ToolSearch"])
                .args(["--allowedTools", tool]),
        };
        let done = self.tool.execute(&mut command, request.input, self.tool.timeout)?;
        match done.status {
            None => Err(SiftError::Assistant("Claude took too long to answer.".into())),
            Some(status) if !status.success() => {
                let reason = parse(&done.out).err().map(|e| e.to_string());
                let reason = reason.filter(|_| !done.out.trim().is_empty()).unwrap_or(done.err);
                let reason: String = reason.trim().chars().take(300).collect();
                Err(SiftError::Assistant(if reason.is_empty() {
                    "Claude stopped before answering.".into()
                } else {
                    reason
                }))
            }
            Some(_) => Ok(done.out),
        }
    }
}

impl Assistant for Claude {
    fn name(&self) -> &'static str {
        "Claude"
    }

    fn answer(&self, request: &Request) -> Result<Value> {
        parse(&self.run(request)?)
    }

    fn install(&self) -> Result<()> {
        self.install_with(INSTALLER)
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

    fn sign_in_command(&self) -> Result<String> {
        Ok(format!("{} auth login", quoted(&self.tool.locate()?.to_string_lossy())))
    }

    fn status(&self) -> Result<AssistantStatus> {
        let Some(program) = self.tool.find()? else {
            return Ok(AssistantStatus::NotInstalled);
        };
        let done = self.tool.execute(
            Command::new(program).args(["auth", "status"]),
            "",
            STATUS_TIMEOUT,
        )?;
        let answer: Option<Value> = serde_json::from_str(done.out.trim()).ok();
        match answer.and_then(|answer| answer["loggedIn"].as_bool()) {
            Some(true) => Ok(AssistantStatus::Ready),
            Some(false) => Ok(AssistantStatus::SignedOut),
            None => Err(SiftError::Assistant(
                "Sift couldn't tell whether Claude is signed in. Claude Code may need an update."
                    .into(),
            )),
        }
    }

    fn sign_in(&self) -> Result<()> {
        let mut command = Command::new(self.tool.locate()?);
        self.tool
            .execute(command.args(["auth", "login"]), "", self.tool.timeout)?
            .succeeded("Claude isn't signed in yet. Try again when you're ready.")
    }

    fn is_connected_to(&self, server: &str) -> Result<bool> {
        Ok(self.connected_server()?.as_deref() == Some(server))
    }

    fn connect_to(&self, server: &str) -> Result<()> {
        match self.connected_server()? {
            Some(current) if current == server => return Ok(()),
            // Left by a copy of Sift that was somewhere else. Any other server keeps its place.
            Some(current) if current.ends_with("/sift-mcp") => {
                self.mcp(&["remove", "--scope", "user", "sift"])?.succeeded(NOT_CONNECTED)?;
            }
            _ => {}
        }
        self.mcp(&["add", "--scope", "user", "sift", "--", server])?.succeeded(NOT_CONNECTED)
    }
}

fn parse(stdout: &str) -> Result<Value> {
    let unexpected = || SiftError::Assistant("Claude's answer could not be read.".into());
    let value: Value = serde_json::from_str(stdout.trim()).map_err(|_| unexpected())?;
    let mut result = match value {
        Value::Array(events) => events.into_iter().next_back().ok_or_else(unexpected)?,
        other => other,
    };
    if result["is_error"].as_bool().unwrap_or(false) {
        let reason = result["result"].as_str().unwrap_or("Claude reported an error.");
        return Err(SiftError::Assistant(if reason.contains("/login") {
            "Claude is signed out. Open Sift's settings to sign in, then try again.".into()
        } else {
            reason.to_owned()
        }));
    }
    match result["structured_output"].take() {
        Value::Null => Err(unexpected()),
        answer => Ok(answer),
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use serde_json::json;
    use std::os::unix::fs::PermissionsExt;
    use std::time::Instant;

    /// Writes a stand-in `claude` that saves its arguments and input beside itself.
    pub fn fake(dir: &Path, body: &str) -> Claude {
        let path = dir.join("claude");
        let script = format!(
            "#!/bin/sh\ncd '{}'\nprintf '%s\\n' \"$@\" > args\ncat > input\necho run >> runs\n{body}\n",
            dir.display()
        );
        std::fs::write(&path, script).unwrap();
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
        Claude::new(Some(path), dir, Duration::from_secs(20))
    }

    pub fn answering(dir: &Path, answer: &Value) -> Claude {
        let reply = json!({ "is_error": false, "structured_output": answer });
        std::fs::write(dir.join("reply.json"), reply.to_string()).unwrap();
        fake(dir, "cat reply.json")
    }

    pub fn runs(dir: &Path) -> usize {
        std::fs::read_to_string(dir.join("runs")).unwrap_or_default().lines().count()
    }

    fn request(input: &str) -> Request<'_> {
        Request {
            system: "system",
            prompt: "prompt",
            input,
            schema: json!({}),
            model: "opus",
            access: Access::None,
        }
    }

    fn ask(claude: &Claude) -> Result<Value> {
        (claude as &dyn Assistant).ask(request("hello"))
    }

    #[test]
    fn returns_the_structured_answer() {
        let dir = tempfile::tempdir().unwrap();
        let claude = answering(dir.path(), &json!({ "a": 1 }));
        assert_eq!(ask(&claude).unwrap(), json!({ "a": 1 }));
        assert_eq!(std::fs::read_to_string(dir.path().join("input")).unwrap(), "hello");
    }

    #[test]
    fn requests_with_a_transcript_get_no_tools_or_settings() {
        let dir = tempfile::tempdir().unwrap();
        ask(&answering(dir.path(), &json!({}))).unwrap();
        let args = std::fs::read_to_string(dir.path().join("args")).unwrap();
        assert!(args.contains("--safe-mode\n--tools\n\n"));
        assert!(!args.contains("--allowedTools"));
    }

    /// Keeps one server the way `claude mcp` does.
    fn with_server(dir: &Path, command: &str) -> Claude {
        std::fs::write(dir.join("server"), command).unwrap();
        fake(
            dir,
            r#"case $2 in
                get) [ -s server ] || exit 1; echo "  Command: $(cat server)" ;;
                remove) : > server ;;
                add) [ -s server ] && { echo "sift already exists" >&2; exit 1; }; printf %s "$7" > server ;;
            esac"#,
        )
    }

    #[test]
    fn connects_meetings_and_replaces_only_an_old_copy_of_sift() {
        let dir = tempfile::tempdir().unwrap();
        let server = "/Applications/My Sift.app/Contents/MacOS/sift-mcp";
        for before in ["", "/old/Sift.app/Contents/MacOS/sift-mcp"] {
            let claude = with_server(dir.path(), before);
            assert!(!claude.is_connected_to(server).unwrap());
            claude.connect_to(server).unwrap();
            assert!(claude.is_connected_to(server).unwrap());
        }
        let claude = with_server(dir.path(), "/usr/local/bin/other");
        assert!(claude.connect_to(server).unwrap_err().to_string().contains("already exists"));
        assert_eq!(
            std::fs::read_to_string(dir.path().join("server")).unwrap(),
            "/usr/local/bin/other"
        );
    }

    #[test]
    fn a_connector_request_names_and_allows_only_its_tool() {
        let dir = tempfile::tempdir().unwrap();
        let claude = answering(dir.path(), &json!({}));
        claude
            .answer(&Request { access: Access::Connector("mcp__x__list"), ..request("") })
            .unwrap();
        let args = std::fs::read_to_string(dir.path().join("args")).unwrap();
        assert!(args.contains("select:mcp__x__list"));
        assert!(args.contains("--allowedTools\nmcp__x__list\n"));
    }

    #[test]
    fn large_input_and_output_do_not_deadlock() {
        let dir = tempfile::tempdir().unwrap();
        let claude = answering(dir.path(), &json!({ "text": "x".repeat(2_000_000) }));
        let input = "y".repeat(2_000_000);
        let answer: Value = claude.answer(&request(&input)).unwrap();
        assert_eq!(answer["text"].as_str().unwrap().len(), 2_000_000);
    }

    #[test]
    fn input_that_is_never_read_is_not_an_error() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("claude");
        std::fs::write(&path, "#!/bin/sh\necho '{\"structured_output\":{\"ok\":true}}'\n").unwrap();
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
        let claude = Claude::new(Some(path), dir.path(), Duration::from_secs(20));
        let input = "y".repeat(2_000_000);
        assert!(claude.answer(&request(&input)).is_ok());
    }

    #[test]
    fn a_hang_is_stopped_along_with_its_children() {
        let dir = tempfile::tempdir().unwrap();
        let mut claude = fake(dir.path(), "sleep 60 & sleep 60");
        claude.tool.timeout = Duration::from_millis(400);
        let started = Instant::now();
        assert!(ask(&claude).unwrap_err().to_string().contains("too long"));
        assert!(started.elapsed() < Duration::from_secs(10));
    }

    #[test]
    fn canceling_stops_a_request() {
        let dir = tempfile::tempdir().unwrap();
        let claude = fake(dir.path(), "sleep 60");
        let started = Instant::now();
        std::thread::scope(|scope| {
            let asking = scope.spawn(|| ask(&claude));
            while runs(dir.path()) == 0 {
                std::thread::sleep(Duration::from_millis(10));
            }
            claude.cancel();
            assert!(asking.join().unwrap().is_err());
        });
        assert!(started.elapsed() < Duration::from_secs(10));
    }

    #[test]
    fn failures_explain_themselves() {
        let dir = tempfile::tempdir().unwrap();
        let logged_out = r#"echo '{"is_error":true,"result":"Please run /login"}'; exit 1"#;
        let message = |body| ask(&fake(dir.path(), body)).unwrap_err().to_string();
        assert!(message(logged_out).starts_with("Claude is signed out."));
        assert_eq!(message("echo broken >&2; exit 2"), "broken");
        assert!(message("echo not json").contains("could not be read"));
        assert!(message("echo '{\"result\":\"plain text\"}'").contains("could not be read"));

        let missing = Claude::new(Some("/nope/claude".into()), dir.path(), Duration::from_secs(1));
        assert!(ask(&missing).unwrap_err().to_string().contains("Claude is not at /nope/claude"));
    }

    #[test]
    fn status_tells_signed_out_from_ready() {
        let dir = tempfile::tempdir().unwrap();
        let status = |body| fake(dir.path(), body).status();
        assert_eq!(status(r#"echo '{"loggedIn":true}'"#).unwrap(), AssistantStatus::Ready);
        let signed_out = r#"echo '{"loggedIn":false,"authMethod":"none"}'; exit 1"#;
        assert_eq!(status(signed_out).unwrap(), AssistantStatus::SignedOut);
        assert_eq!(std::fs::read_to_string(dir.path().join("args")).unwrap(), "auth\nstatus\n");
        assert!(status("echo \"unknown command 'auth'\" >&2; exit 1").is_err());
    }

    #[test]
    fn a_wrong_configured_path_is_not_mistaken_for_a_missing_install() {
        let dir = tempfile::tempdir().unwrap();
        let claude = Claude::new(Some("/nope/claude".into()), dir.path(), Duration::from_secs(1));
        assert!(claude.status().is_err());
        let working = fake(dir.path(), r#"echo '{"loggedIn":true}'"#);
        claude.set_path(Some(working.tool.locate().unwrap()));
        assert_eq!(claude.status().unwrap(), AssistantStatus::Ready);
    }

    #[test]
    fn a_failed_install_or_sign_in_says_why() {
        let dir = tempfile::tempdir().unwrap();
        let claude = fake(dir.path(), "exit 0");
        claude.sign_in().unwrap();
        assert_eq!(std::fs::read_to_string(dir.path().join("args")).unwrap(), "auth\nlogin\n");
        claude.install_with("exit 0").unwrap();
        let failed = claude.install_with("echo progress >&2; echo no network >&2; exit 6");
        assert!(failed.unwrap_err().to_string().ends_with("try again. (no network)"));
        assert!(fake(dir.path(), "exit 1").sign_in().is_err());
    }
}
