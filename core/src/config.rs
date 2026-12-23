use crate::error::{PathContext, Result, SiftError};
use serde::Deserialize;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Config {
    pub notes_dir: PathBuf,
    pub owner_name: Option<String>,
    pub claude_path: Option<PathBuf>,
    pub notes_model: String,
    pub use_calendar: bool,
    pub audio_retention_days: u32,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            notes_dir: "~/Sift".into(),
            owner_name: None,
            claude_path: None,
            notes_model: "opus".into(),
            use_calendar: true,
            audio_retention_days: 7,
        }
    }
}

impl Config {
    pub fn load(path: &Path) -> Result<Self> {
        let mut config: Self = match std::fs::read_to_string(path) {
            Ok(text) => toml::from_str(&text)
                .map_err(|e| SiftError::Config(format!("{} is not valid: {e}", path.display())))?,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Self::default(),
            Err(e) => return Err(e).at("read", path),
        };
        config.notes_dir = expand_home(&config.notes_dir);
        config.claude_path = config.claude_path.as_deref().map(expand_home);
        if !config.notes_dir.is_absolute() {
            return Err(SiftError::Config("notes_dir must be a full path or start with ~/".into()));
        }
        Ok(config)
    }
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
    fn mistakes_are_reported_not_ignored() {
        assert!(load("notes_dir = 3").is_err());
        assert!(load("note_dir = \"~/x\"").is_err());
        assert!(load("notes_dir = \"relative\"").is_err());
        assert!(
            load("notes_dir = \"~/Notes/Meetings\"").unwrap().notes_dir.ends_with("Notes/Meetings")
        );
    }
}
