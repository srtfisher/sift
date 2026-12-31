//! The calls Sift makes to a sync server. Everything it sends about a meeting is sealed first.

use crate::error::{Result, SiftError};
use base64::{Engine as _, engine::general_purpose::STANDARD};
use serde_json::{Value, json};
use std::time::Duration;
use ureq::tls::{RootCerts, TlsConfig};

pub struct Client {
    agent: ureq::Agent,
    base: String,
    token: String,
}

/// What the server did with a pushed part.
#[derive(Debug, PartialEq)]
pub enum Push {
    Stored {
        version: u32,
    },
    /// Another device changed it first. The number is the version to send next time, or 0.
    Stale {
        version: u32,
    },
    /// The meeting was deleted on the web.
    Deleted {
        meeting_version: u32,
    },
    /// This Mac holds an older key than the account's.
    KeyOutOfDate,
    Full,
    /// The server is limiting requests. Stop and come back later.
    Busy,
    /// This part is over the server's size limit.
    TooLarge,
}

pub struct Account {
    pub id: String,
    pub email: String,
    pub generation: Option<u32>,
    /// The AI apps the account has let read its notes.
    pub ai_apps: Vec<String>,
}

impl Client {
    pub fn new(server: &str, token: &str) -> Self {
        // The Mac's own list of trusted certificates, so a server with a private one works too.
        let tls = TlsConfig::builder().root_certs(RootCerts::PlatformVerifier).build();
        let config = ureq::Agent::config_builder()
            .tls_config(tls)
            .http_status_as_error(false)
            .timeout_global(Some(Duration::from_secs(60)))
            .build();
        Self {
            agent: ureq::Agent::new_with_config(config),
            base: format!("{}/api/v1", server.trim_end_matches('/')),
            token: token.to_owned(),
        }
    }

    pub fn account(&self) -> Result<Account> {
        let body = self.expect(self.call("GET", "/account", None, &[])?)?;
        Ok(Account {
            id: string(&body, "id")?,
            email: string(&body, "email")?,
            generation: body["generation"].as_u64().map(|g| g as u32),
            ai_apps: body["ai_apps"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|name| name.as_str().map(str::to_owned))
                .collect(),
        })
    }

    /// The account's sealed key, or `None` when sync has never been set up.
    pub fn key(&self) -> Result<Option<String>> {
        match self.call("GET", "/key", None, &[])? {
            (404, _) => Ok(None),
            other => Ok(Some(self.expect(other)?.to_string())),
        }
    }

    pub fn put_key(&self, wrap: &str) -> Result<()> {
        self.expect(self.call("PUT", "/key", Some(wrap.to_owned()), &[])?).map(|_| ())
    }

    pub fn push(
        &self,
        meeting: &str,
        part: &str,
        sealed: &[u8],
        generation: u32,
        seen: Option<u32>,
        revive: Option<u32>,
    ) -> Result<Push> {
        let body = json!({ "sealed": STANDARD.encode(sealed), "generation": generation });
        let seen = seen.map_or("*".to_owned(), |version| version.to_string());
        let revive = revive.map(|version| version.to_string());
        let mut headers = vec![("If-Match", seen.as_str())];
        if let Some(revive) = &revive {
            headers.push(("X-Sift-Revive", revive));
        }
        let path = format!("/items/{meeting}/{part}");
        match self.call("PUT", &path, Some(body.to_string()), &headers)? {
            (200, body) => Ok(Push::Stored { version: number(&body, "version")? }),
            (412, body) => Ok(Push::Stale { version: number(&body, "version")? }),
            (410, body) => Ok(Push::Deleted { meeting_version: number(&body, "meeting_version")? }),
            (409, _) => Ok(Push::KeyOutOfDate),
            (507, _) => Ok(Push::Full),
            (429, _) => Ok(Push::Busy),
            (413, _) => Ok(Push::TooLarge),
            other => self.expect(other).and_then(|_| Err(unexpected())),
        }
    }

    /// Deletes a meeting on the web and returns its tombstone's version.
    pub fn delete(&self, meeting: &str) -> Result<u32> {
        let body = self.expect(self.call("DELETE", &format!("/items/{meeting}"), None, &[])?)?;
        Ok(body["meeting_version"].as_u64().unwrap_or(0) as u32)
    }

    /// The version of a meeting's tombstone, when the meeting is deleted on the web.
    pub fn tombstone(&self, meeting: &str) -> Result<Option<u32>> {
        let body = self.expect(self.call("GET", "/items", None, &[])?)?;
        let found = body["meetings"].as_array().into_iter().flatten().find(|m| m["id"] == meeting);
        Ok(found
            .filter(|m| !m["deleted_at"].is_null())
            .and_then(|m| m["version"].as_u64())
            .map(|version| version as u32))
    }

    /// Exchanges the code from the approval page for this Mac's token.
    pub fn exchange(server: &str, code: &str, verifier: &str) -> Result<(String, Account)> {
        let client = Self::new(server, "");
        let body = json!({ "code": code, "verifier": verifier }).to_string();
        let body = match client.call("POST", "/devices/token", Some(body), &[])? {
            (422, _) => {
                return Err(SiftError::Sync(
                    "That sign-in has expired. Turn on sync again to start over.".into(),
                ));
            }
            other => client.expect(other)?,
        };
        let account = Account {
            id: string(&body["account"], "id")?,
            email: string(&body["account"], "email")?,
            generation: None,
            ai_apps: Vec::new(),
        };
        Ok((string(&body, "token")?, account))
    }

    fn call(
        &self,
        method: &str,
        path: &str,
        body: Option<String>,
        headers: &[(&str, &str)],
    ) -> Result<(u16, Value)> {
        let url = format!("{}{path}", self.base);
        let unreachable = |_| {
            SiftError::Sync("Couldn't reach the sync server. Sift will try again later.".into())
        };
        let common =
            [("Accept", "application/json"), ("Authorization", &format!("Bearer {}", self.token))];
        let mut response = match (method, body) {
            ("GET", _) | ("DELETE", _) => {
                let mut request =
                    if method == "GET" { self.agent.get(&url) } else { self.agent.delete(&url) };
                for (name, value) in common.iter().chain(headers) {
                    request = request.header(*name, *value);
                }
                request.call().map_err(unreachable)?
            }
            (_, body) => {
                let mut request =
                    if method == "PUT" { self.agent.put(&url) } else { self.agent.post(&url) };
                for (name, value) in common.iter().chain(headers) {
                    request = request.header(*name, *value);
                }
                request
                    .header("Content-Type", "application/json")
                    .send(body.unwrap_or_default())
                    .map_err(unreachable)?
            }
        };
        let status = response.status().as_u16();
        let text = response.body_mut().read_to_string().unwrap_or_default();
        Ok((status, serde_json::from_str(&text).unwrap_or(Value::Null)))
    }

    fn expect(&self, (status, body): (u16, Value)) -> Result<Value> {
        match status {
            200..=299 => Ok(body),
            401 => Err(SiftError::Sync(
                "This Mac is signed out of sync. Turn on sync again to sign back in.".into(),
            )),
            429 => {
                Err(SiftError::Sync("The sync server is busy. Sift will try again later.".into()))
            }
            _ => Err(SiftError::Sync(format!(
                "The sync server answered with an error ({status}). Sift will try again later."
            ))),
        }
    }
}

fn string(body: &Value, key: &str) -> Result<String> {
    body[key].as_str().map(str::to_owned).ok_or_else(unexpected)
}

fn number(body: &Value, key: &str) -> Result<u32> {
    body[key].as_u64().map(|n| n as u32).ok_or_else(unexpected)
}

fn unexpected() -> SiftError {
    SiftError::Sync("The sync server sent an answer Sift doesn't understand.".into())
}
