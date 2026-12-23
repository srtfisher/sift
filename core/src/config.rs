use crate::assistant::Provider;
use crate::error::{PathContext, Result, SiftError, write_atomically};
use serde::Deserialize;
use std::path::{Path, PathBuf};
use toml_edit::{DocumentMut, Item, Value};

#[derive(Debug, Clone, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Config {
    pub notes_dir: PathBuf,
    pub owner_name: Option<String>,
    pub provider: Provider,
    pub claude_path: Option<PathBuf>,
    pub codex_path: Option<PathBuf>,
    /// The Claude model.
    pub notes_model: String,
    /// Empty for Codex's own default, since OpenAI's model names change often.
    pub openai_model: String,
    pub use_calendar: bool,
    pub audio_retention_days: u32,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            notes_dir: "~/Sift".into(),
            owner_name: None,
            provider: Provider::Claude,
            claude_path: None,
            codex_path: None,
            notes_model: "opus".into(),
            openai_model: String::new(),
            use_calendar: true,
            audio_retention_days: 7,
        }
    }
}

impl Config {
    pub fn load(path: &Path) -> Result<Self> {
        Self::parse(&read(path)?, path)
    }

    fn parse(text: &str, path: &Path) -> Result<Self> {
        let mut config: Self = toml::from_str(text).map_err(|e| invalid(path, e))?;
        config.notes_dir = expand_home(&config.notes_dir);
        for path in [&mut config.claude_path, &mut config.codex_path] {
            *path = path.take().filter(|p| !p.as_os_str().is_empty()).map(|p| expand_home(&p));
        }
        if !config.notes_dir.is_absolute() {
            return Err(SiftError::Config("notes_dir must be a full path or start with ~/".into()));
        }
        Ok(config)
    }
}

/// Changes only the given keys, keeping the owner's other settings and comments.
pub fn edit(path: &Path, changes: Vec<(&str, Value)>) -> Result<Config> {
    let mut document: DocumentMut = read(path)?.parse().map_err(|e| invalid(path, e))?;
    for (key, mut value) in changes {
        // A comment at the end of the line belongs to the value being replaced.
        if let Some(old) = document.get(key).and_then(Item::as_value) {
            *value.decor_mut() = old.decor().clone();
        }
        document[key] = Item::Value(value);
    }
    let text = document.to_string();
    let config = Config::parse(&text, path)?;
    write_atomically(path, &text)?;
    Ok(config)
}

fn read(path: &Path) -> Result<String> {
    match std::fs::read_to_string(path) {
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(String::new()),
        text => text.at("read", path),
    }
}

fn invalid(path: &Path, error: impl std::fmt::Display) -> SiftError {
    SiftError::Config(format!("{} is not valid: {error}", path.display()))
}

pub fn expand_home(path: &Path) -> PathBuf {
    match (path.strip_prefix("~"), std::env::var_os("HOME")) {
        (Ok(rest), Some(home)) => PathBuf::from(home).join(rest),
        _ => path.to_owned(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn load(text: &str) -> Result<Config> {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("config.toml");
        std::fs::write(&path, text).unwrap();
        Config::load(&path)
    }

    #[test]
    fn a_missing_file_uses_defaults() {
        let config = Config::load(Path::new("/nonexistent/config.toml")).unwrap();
        assert_eq!(config.audio_retention_days, 7);
        assert!(config.notes_dir.is_absolute() && config.notes_dir.ends_with("Sift"));
    }

    #[test]
    fn editing_keeps_other_settings_and_comments() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("config.toml");
        std::fs::write(
            &path,
            "# mine\nnotes_model = \"opus\" # best\n\n# weekly\naudio_retention_days = 7\n",
        )
        .unwrap();
        let changes = vec![("notes_model", "sonnet".into()), ("use_calendar", false.into())];
        let config = edit(&path, changes).unwrap();
        assert_eq!((config.notes_model.as_str(), config.use_calendar), ("sonnet", false));
        assert_eq!(
            std::fs::read_to_string(&path).unwrap(),
            "# mine\nnotes_model = \"sonnet\" # best\n\n# weekly\naudio_retention_days = 7\nuse_calendar = false\n"
        );
    }

    #[test]
    fn an_edit_that_would_not_load_again_is_not_saved() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("config.toml");
        assert!(edit(&path, vec![("audio_retention_days", (-1).into())]).is_err());
        assert!(!path.exists());
        std::fs::write(&path, "half = ").unwrap();
        assert!(edit(&path, vec![("use_calendar", true.into())]).is_err());
        assert_eq!(std::fs::read_to_string(&path).unwrap(), "half = ");
    }

    #[test]
    fn an_empty_claude_path_means_find_it() {
        assert_eq!(load("claude_path = \"\"").unwrap().claude_path, None);
    }

    #[test]
    fn claude_writes_the_notes_unless_told_otherwise() {
        assert_eq!(load("").unwrap().provider, Provider::Claude);
        assert_eq!(load("provider = \"openai\"").unwrap().provider, Provider::OpenAi);
        assert!(load("provider = \"other\"").is_err());
    }

    #[test]
    fn mistakes_are_reported_not_ignored() {
        assert!(load("notes_dir = 3").is_err());
        assert!(load("note_dir = \"~/x\"").is_err());
        assert!(load("notes_dir = \"relative\"").is_err());
        assert!(
            load("notes_dir = \"~/Notes/Meetings\"").unwrap().notes_dir.ends_with("Notes/Meetings")
        );
    }
}
