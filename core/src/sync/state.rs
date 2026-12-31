//! What this Mac remembers about syncing, kept in `sync.json` beside the settings.

use crate::error::{PathContext, Result, write_atomically};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

pub const DEFAULT_SERVER: &str = "https://siftnotes.xyz";

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct State {
    /// Empty for Sift's own server.
    pub server: String,
    pub account_id: Option<String>,
    pub email: Option<String>,
    pub enabled: bool,
    /// The generation of the key this Mac holds.
    pub generation: u32,
    /// The notes folder that was last synced, to notice when it changes.
    pub notes_dir: Option<PathBuf>,
    /// Milliseconds since 1970.
    pub last_synced_at: Option<i64>,
    /// Why sync is not running, in words to show the owner.
    pub paused: Option<String>,
    pub meetings: BTreeMap<String, Synced>,
    /// AI apps the account has connected on the web, as of the last sync.
    pub ai_apps: Vec<String>,
    /// Meetings deleted here whose deletion the server has not heard of yet.
    pub pending_deletes: Vec<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Synced {
    pub folder: String,
    pub title: String,
    pub parts: BTreeMap<String, Pushed>,
    /// Set once this meeting is deleted on the web. Pushing it again needs this number.
    pub tombstone: Option<u32>,
    /// The server refused it because another Mac deleted it.
    pub refused: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Pushed {
    /// SHA-256 of the text as last pushed.
    pub hash: String,
    pub version: u32,
}

impl State {
    pub fn load(path: &Path) -> Self {
        std::fs::read_to_string(path)
            .ok()
            .and_then(|text| serde_json::from_str(&text).ok())
            .unwrap_or_default()
    }

    pub fn save(&self, path: &Path) -> Result<()> {
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir).at("create", dir)?;
        }
        let text = serde_json::to_string_pretty(self).expect("sync state is plain data");
        write_atomically(path, &(text + "\n"))
    }

    pub fn server(&self) -> &str {
        if self.server.is_empty() { DEFAULT_SERVER } else { &self.server }
    }

    pub fn signed_in(&self) -> bool {
        self.account_id.is_some()
    }
}
