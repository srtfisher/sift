//! Runs a command-line tool that is installed on this Mac, such as `claude` or `codex`.

use crate::error::{Result, SiftError};
use std::io::{Read, Write};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitStatus, Stdio};
use std::sync::{Mutex, RwLock};
use std::time::{Duration, Instant};

pub struct Tool {
    /// What the owner knows it as.
    name: &'static str,
    command: &'static str,
    /// Where else to look, after the usual places.
    fallback: &'static str,
    path: RwLock<Option<PathBuf>>,
    pub work_dir: PathBuf,
    pub timeout: Duration,
    running: Mutex<Vec<i32>>,
}

impl Tool {
    pub fn new(
        (name, command, fallback): (&'static str, &'static str, &'static str),
        configured: Option<PathBuf>,
        work_dir: &Path,
        timeout: Duration,
    ) -> Self {
        Self {
            name,
            command,
            fallback,
            path: RwLock::new(configured),
            work_dir: work_dir.to_owned(),
            timeout,
            running: Mutex::default(),
        }
    }

    pub fn set_path(&self, configured: Option<PathBuf>) {
        *self.path.write().unwrap() = configured;
    }

    /// Stops every command in progress.
    pub fn cancel(&self) {
        for pid in self.running.lock().unwrap().iter() {
            kill_group(*pid);
        }
    }

    /// The command's full path, or nothing if it isn't installed. A wrong path chosen by the owner
    /// is an error.
    pub fn find(&self) -> Result<Option<PathBuf>> {
        match &*self.path.read().unwrap() {
            Some(path) if path.is_file() => Ok(Some(path.clone())),
            Some(path) => Err(SiftError::Assistant(format!(
                "{} is not at {}. Change where Sift looks for it in Sift's settings.",
                self.name,
                path.display()
            ))),
            None => Ok(std::env::split_paths(&search_path())
                .map(|dir| dir.join(self.command))
                .chain([PathBuf::from(self.fallback)])
                .find(|path| path.is_file())),
        }
    }

    pub fn locate(&self) -> Result<PathBuf> {
        self.find()?.ok_or_else(|| {
            SiftError::Assistant(format!(
                "{} is not on this Mac yet. Open Sift's settings to add it.",
                self.name
            ))
        })
    }

    pub fn execute(
        &self,
        command: &mut Command,
        input: &str,
        timeout: Duration,
    ) -> Result<Finished> {
        let mut child = command
            .current_dir(&self.work_dir)
            .env("PATH", search_path())
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .process_group(0)
            .spawn()
            .map_err(|e| {
                SiftError::Assistant(format!(
                    "Could not run {}: {e}",
                    command.get_program().display()
                ))
            })?;

        let pid = child.id() as i32;
        self.running.lock().unwrap().push(pid);
        let mut stdin = child.stdin.take().expect("stdin is piped");
        let stdout = child.stdout.take().expect("stdout is piped");
        let stderr = child.stderr.take().expect("stderr is piped");

        let (status, out, err) = std::thread::scope(|scope| {
            scope.spawn(move || stdin.write_all(input.as_bytes()));
            let out = scope.spawn(move || read_all(stdout));
            let err = scope.spawn(move || read_all(stderr));
            let deadline = Instant::now() + timeout;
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
        Ok(Finished { status, out, err })
    }
}

pub struct Finished {
    /// Missing when the command was stopped for taking too long.
    pub status: Option<ExitStatus>,
    pub out: String,
    pub err: String,
}

impl Finished {
    pub fn succeeded(self, problem: &str) -> Result<()> {
        if self.status.is_some_and(|status| status.success()) {
            return Ok(());
        }
        let reason = self.err.trim().lines().next_back().unwrap_or_default();
        let reason: String = reason.chars().take(200).collect();
        Err(SiftError::Assistant(if reason.is_empty() {
            problem.into()
        } else {
            format!("{problem} ({reason})")
        }))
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

pub fn quoted(text: &str) -> String {
    format!("'{}'", text.replace('\'', r"'\''"))
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use std::os::unix::fs::PermissionsExt;

    /// Linux won't run a file that is open for writing, and a command that another test starts at
    /// that moment inherits the open file. `cp` writes it instead, so this process never has it open.
    pub fn write_script(path: &Path, script: &str) {
        let draft = path.with_extension("draft");
        std::fs::write(&draft, script).unwrap();
        std::fs::set_permissions(&draft, std::fs::Permissions::from_mode(0o755)).unwrap();
        assert!(Command::new("cp").arg("-p").args([&draft, path]).status().unwrap().success());
        std::fs::remove_file(draft).unwrap();
    }
}
