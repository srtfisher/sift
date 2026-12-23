//! What Sift needs from whichever AI service writes the notes.

use crate::error::{Result, SiftError};
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::path::PathBuf;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
#[serde(rename_all = "lowercase")]
pub enum Provider {
    Claude,
    OpenAi,
}

impl Provider {
    pub fn key(self) -> &'static str {
        match self {
            Self::Claude => "claude",
            Self::OpenAi => "openai",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum AssistantStatus {
    NotInstalled,
    SignedOut,
    Ready,
}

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
    /// Empty for the service's own default.
    pub model: &'a str,
    pub access: Access<'a>,
}

pub trait Assistant: Send + Sync {
    fn name(&self) -> &'static str;

    /// Returns an answer that follows the request's schema.
    fn answer(&self, request: &Request) -> Result<Value>;

    fn status(&self) -> Result<AssistantStatus>;

    /// Installs the service's command for this user. Only call when the owner has just asked for it.
    fn install(&self) -> Result<()>;

    /// Opens the service's sign-in page in the browser and waits for the owner to finish there.
    fn sign_in(&self) -> Result<()>;

    /// A shell command that signs in with a code instead.
    fn sign_in_command(&self) -> Result<String>;

    /// Whether the service's own apps read past meetings through this copy of `sift-mcp`.
    fn is_connected_to(&self, server: &str) -> Result<bool>;

    /// Lets the service's own apps use `sift-mcp`. Only call when the owner has just asked for it.
    fn connect_to(&self, server: &str) -> Result<()>;

    fn is_installed(&self) -> bool;

    fn set_path(&self, configured: Option<PathBuf>);

    /// Stops everything in progress.
    fn cancel(&self);
}

impl dyn Assistant + '_ {
    pub fn ask<T: DeserializeOwned>(&self, request: Request) -> Result<T> {
        serde_json::from_value(self.answer(&request)?).map_err(|e| {
            SiftError::Assistant(format!("{}'s answer was not in the right form: {e}", self.name()))
        })
    }
}
