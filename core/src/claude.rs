//! Runs the installed `claude` command and returns its schema-checked answer.

use crate::error::{Result, SiftError};
use serde::de::DeserializeOwned;
use serde_json::Value;
use std::io::{Read, Write};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::Mutex;
use std::time::{Duration, Instant};

pub enum Access<'a> {
    /// No tools, connectors or personal settings. Required whenever a transcript is in the input.
    None,
    /// One claude.ai connector tool, by its full name.
    Connector(&'a str),
}

pub struct Request<'a> {
    pub system: &'a str,
    pub prompt: &'a str,
    pub input: &'a str,
    pub schema: Value,
    pub model: &'a str,
    pub access: Access<'a>,
}

pub struct Claude {
    path: Option<PathBuf>,
    work_dir: PathBuf,
    timeout: Duration,
    running: Mutex<Vec<i32>>,
}

impl Claude {
    pub fn new(configured: Option<PathBuf>, work_dir: &Path, timeout: Duration) -> Self {
        Self { path: configured, work_dir: work_dir.to_owned(), timeout, running: Mutex::default() }
    }

    pub fn ask<T: DeserializeOwned>(&self, request: Request) -> Result<T> {
        let stdout = self.run(&request)?;
        let answer = parse(&stdout)?;
        serde_json::from_value(answer).map_err(|e| {
            SiftError::Claude(format!("Claude's answer was not in the right form: {e}"))
        })
    }

    /// Stops every request in progress.
    pub fn cancel(&self) {
        for pid in self.running.lock().unwrap().iter() {
            kill_group(*pid);
        }
    }

    fn run(&self, request: &Request) -> Result<String> {
        let program = self.locate()?;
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
        let mut child = command
            .current_dir(&self.work_dir)
            .env("PATH", search_path())
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .process_group(0)
            .spawn()
            .map_err(|e| SiftError::Claude(format!("Could not run {}: {e}", program.display())))?;

        let pid = child.id() as i32;
        self.running.lock().unwrap().push(pid);
        let mut stdin = child.stdin.take().expect("stdin is piped");
        let stdout = child.stdout.take().expect("stdout is piped");
        let stderr = child.stderr.take().expect("stderr is piped");

        let (status, out, err) = std::thread::scope(|scope| {
            scope.spawn(move || stdin.write_all(request.input.as_bytes()));
            let out = scope.spawn(move || read_all(stdout));
            let err = scope.spawn(move || read_all(stderr));
            let deadline = Instant::now() + self.timeout;
            let status = loop {
                match child.try_wait() {
                    Ok(Some(status)) => break Some(status),
                    Ok(None) if Instant::now() < deadline => {
                        std::thread::sleep(Duration::from_millis(25));
                    }
                    _ => break None,
                }
            };
            // Also ends helpers that would otherwise hold the pipes open and block the readers.
            kill_group(pid);
            let _ = child.wait();
            (status, out.join().unwrap_or_default(), err.join().unwrap_or_default())
        });
        self.running.lock().unwrap().retain(|p| *p != pid);

        match status {
            None => Err(SiftError::Claude("Claude took too long to answer.".into())),
            Some(status) if !status.success() => {
                let reason = parse(&out).err().map(|e| e.to_string());
                let reason = reason.filter(|_| !out.trim().is_empty()).unwrap_or(err);
                let reason: String = reason.trim().chars().take(300).collect();
                Err(SiftError::Claude(if reason.is_empty() {
                    "Claude stopped before answering.".into()
                } else {
                    reason
                }))
            }
            Some(_) => Ok(out),
        }
    }

    pub fn locate(&self) -> Result<PathBuf> {
        let missing = || {
            SiftError::Claude(
                "Could not find the claude command. Install Claude Code, or set claude_path in config.toml.".into(),
            )
        };
        match &self.path {
            Some(path) => path.is_file().then(|| path.clone()).ok_or_else(missing),
            None => std::env::split_paths(&search_path())
                .map(|dir| dir.join("claude"))
                .find(|path| path.is_file())
                .ok_or_else(missing),
        }
    }
}

/// Apps opened from Finder or at login do not get the shell's PATH.
fn search_path() -> std::ffi::OsString {
    let home = PathBuf::from(std::env::var_os("HOME").unwrap_or_default());
    let mut dirs = vec![home.join(".local/bin"), home.join(".claude/local")];
    dirs.extend(["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"].map(PathBuf::from));
    std::env::join_paths(dirs).unwrap_or_default()
}

fn kill_group(pid: i32) {
    // SAFETY: kill has no memory effects; a group that has already exited returns an error.
    unsafe { libc::kill(-pid, libc::SIGKILL) };
}

fn read_all(mut from: impl Read) -> String {
    let mut bytes = Vec::new();
    let _ = from.read_to_end(&mut bytes);
    String::from_utf8_lossy(&bytes).into_owned()
}

fn parse(stdout: &str) -> Result<Value> {
    let unexpected = || SiftError::Claude("Claude's answer could not be read.".into());
    let value: Value = serde_json::from_str(stdout.trim()).map_err(|_| unexpected())?;
    let mut result = match value {
        Value::Array(events) => events.into_iter().next_back().ok_or_else(unexpected)?,
        other => other,
    };
    if result["is_error"].as_bool().unwrap_or(false) {
        let reason = result["result"].as_str().unwrap_or("Claude reported an error.");
        return Err(SiftError::Claude(if reason.contains("/login") {
            "Claude is signed out. Run claude in Terminal, sign in, then try again.".into()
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
        claude.ask(request("hello"))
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

    #[test]
    fn a_connector_request_names_and_allows_only_its_tool() {
        let dir = tempfile::tempdir().unwrap();
        let claude = answering(dir.path(), &json!({}));
        claude
            .ask::<Value>(Request { access: Access::Connector("mcp__x__list"), ..request("") })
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
        let answer: Value = claude.ask(request(&input)).unwrap();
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
        assert!(claude.ask::<Value>(request(&input)).is_ok());
    }

    #[test]
    fn a_hang_is_stopped_along_with_its_children() {
        let dir = tempfile::tempdir().unwrap();
        let mut claude = fake(dir.path(), "sleep 60 & sleep 60");
        claude.timeout = Duration::from_millis(400);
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
        assert!(ask(&missing).unwrap_err().to_string().contains("Install Claude Code"));
    }
}
