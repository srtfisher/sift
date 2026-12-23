//! Adds `sift-mcp` to the settings file Claude Desktop reads its MCP servers from.

use crate::error::{PathContext, Result, SiftError};
use serde_json::{Map, Value, json};
use std::io::Write;
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::Path;

pub const CONFIG: &str = "~/Library/Application Support/Claude/claude_desktop_config.json";

pub fn is_connected(config: &Path, server: &str) -> Result<bool> {
    Ok(command(&read(config)?) == Some(server))
}

/// Changes only Sift's entry. Only call when the owner has just asked for it.
pub fn connect(config: &Path, server: &str) -> Result<()> {
    let mut settings = read(config)?;
    match command(&settings) {
        Some(current) if current == server => return Ok(()),
        // Left by a copy of Sift that was somewhere else. Any other server keeps its place.
        Some(current) if current.ends_with("/sift-mcp") => {}
        None if settings["mcpServers"]["sift"].is_null() => {}
        _ => {
            return Err(SiftError::Assistant(
                "Claude Desktop already has a different server named sift.".into(),
            ));
        }
    }
    let servers = settings
        .as_object_mut()
        .map(|settings| settings.entry("mcpServers").or_insert_with(|| json!({})))
        .and_then(Value::as_object_mut)
        .ok_or_else(unreadable)?;
    servers.insert("sift".into(), json!({ "command": server }));
    write(config, &format!("{settings:#}\n"))
}

fn command(settings: &Value) -> Option<&str> {
    settings["mcpServers"]["sift"]["command"].as_str()
}

fn read(config: &Path) -> Result<Value> {
    let text = match std::fs::read_to_string(config) {
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => String::new(),
        text => text.at("read", config)?,
    };
    if text.trim().is_empty() {
        return Ok(Value::Object(Map::new()));
    }
    serde_json::from_str(&text).ok().filter(Value::is_object).ok_or_else(unreadable)
}

fn unreadable() -> SiftError {
    SiftError::Assistant("Claude Desktop's settings file has a mistake in it, so Sift left it alone. In Claude, choose Settings → Developer → Edit Config to fix it.".into())
}

/// Replaces the file in one step. It can hold other servers' passwords, so it stays as private as
/// it was, and a link to a file kept somewhere else stays a link.
fn write(config: &Path, text: &str) -> Result<()> {
    let path = config.canonicalize().unwrap_or_else(|_| config.to_owned());
    if let Some(folder) = path.parent() {
        std::fs::create_dir_all(folder).at("create", folder)?;
    }
    let mode = std::fs::metadata(&path).map_or(0o600, |m| m.permissions().mode() & 0o777);
    let temporary = path.with_extension("json.sift-tmp");
    let _ = std::fs::remove_file(&temporary);
    std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(mode)
        .open(&temporary)
        .and_then(|mut file| file.write_all(text.as_bytes()))
        .at("write", &temporary)?;
    std::fs::rename(&temporary, &path).at("write", &path)
}

#[cfg(test)]
mod tests {
    use super::*;

    const SERVER: &str = "/Applications/Sift.app/Contents/MacOS/sift-mcp";

    fn mode(path: &Path) -> u32 {
        std::fs::metadata(path).unwrap().permissions().mode() & 0o777
    }

    #[test]
    fn adds_sift_and_keeps_everything_else() {
        let dir = tempfile::tempdir().unwrap();
        let real = dir.path().join("real.json");
        let config = dir.path().join("config.json");
        std::os::unix::fs::symlink(&real, &config).unwrap();
        for old in ["", r#","sift":{"command":"/old/sift-mcp"}"#] {
            let before = format!(
                r#"{{"z":1.5,"mcpServers":{{"other":{{"env":{{"KEY":"x"}}}}{old}}},"a":{{"b":[]}}}}"#
            );
            std::fs::write(&real, before).unwrap();
            std::fs::set_permissions(&real, std::fs::Permissions::from_mode(0o600)).unwrap();
            assert!(!is_connected(&config, SERVER).unwrap());
            connect(&config, SERVER).unwrap();
            assert!(is_connected(&config, SERVER).unwrap());
            let after: Value =
                serde_json::from_str(&std::fs::read_to_string(&real).unwrap()).unwrap();
            assert_eq!(
                after.to_string(),
                format!(
                    r#"{{"z":1.5,"mcpServers":{{"other":{{"env":{{"KEY":"x"}}}},"sift":{{"command":"{SERVER}"}}}},"a":{{"b":[]}}}}"#
                )
            );
            assert_eq!(mode(&real), 0o600);
            assert!(config.is_symlink());
        }
    }

    #[test]
    fn starts_a_private_file_when_there_is_none() {
        let dir = tempfile::tempdir().unwrap();
        let config = dir.path().join("Claude/config.json");
        assert!(!is_connected(&config, SERVER).unwrap());
        connect(&config, SERVER).unwrap();
        assert!(is_connected(&config, SERVER).unwrap());
        assert_eq!(mode(&config), 0o600);
    }

    #[test]
    fn leaves_a_file_it_cannot_safely_change_alone() {
        let dir = tempfile::tempdir().unwrap();
        let config = dir.path().join("config.json");
        for text in [
            "{ half",
            "[]",
            r#"{"mcpServers":[]}"#,
            r#"{"mcpServers":{"sift":{"command":"/usr/bin/other"}}}"#,
            r#"{"mcpServers":{"sift":{"url":"https://example.com"}}}"#,
        ] {
            std::fs::write(&config, text).unwrap();
            assert!(connect(&config, SERVER).is_err(), "{text}");
            assert_eq!(std::fs::read_to_string(&config).unwrap(), text);
        }
    }
}
