//! Optional sync to the web. One way: this Mac pushes sealed copies of its meetings,
//! and nothing on the web ever changes a file here beyond adding a `sync_id`.

mod client;
mod scan;
mod state;

use crate::archive::Archive;
use crate::engine::Engine;
use crate::error::{Held, Result, SiftError};
use base64::{Engine as _, engine::general_purpose::URL_SAFE_NO_PAD};
use client::{Client, Push};
use sha2::{Digest, Sha256};
use sift_seal::{ItemContext, KeyWrap, MasterKey};
use state::{State, Synced};
use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::Mutex;

/// One sync at a time, so two runs never push the same part twice.
static RUNNING: Mutex<()> = Mutex::new(());
/// Held for each read-change-save of `sync.json`.
static STATE: Mutex<()> = Mutex::new(());

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct SyncStatus {
    pub signed_in: bool,
    pub enabled: bool,
    pub email: Option<String>,
    pub server: String,
    /// Milliseconds since 1970.
    pub last_synced_at: Option<i64>,
    /// Why sync is not running, in words to show the owner.
    pub paused: Option<String>,
    /// On the web, but no longer in the notes folder. Sift did not delete them.
    pub missing: Vec<SyncedMeeting>,
    /// Deleted on the web by another Mac, and still here.
    pub refused: Vec<SyncedMeeting>,
    /// AI apps that can read the synced notes through Sift's server.
    pub ai_apps: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct SyncedMeeting {
    pub sync_id: String,
    pub title: String,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct ConnectRequest {
    /// The page to open in the browser.
    pub url: String,
    /// Kept by the app and sent back with the code, to prove the code is being used by Sift.
    pub verifier: String,
}

#[derive(Debug, Clone, Default, PartialEq, uniffi::Record)]
pub struct SyncReport {
    pub pushed: u32,
    pub deleted: u32,
    pub failed: u32,
}

/// Sync for one notes folder and one `sync.json`.
pub struct Sync {
    state_path: PathBuf,
    archive: Archive,
}

impl Sync {
    pub fn new(state_path: PathBuf, archive: Archive) -> Self {
        Self { state_path, archive }
    }

    fn state(&self) -> State {
        State::load(&self.state_path)
    }

    pub fn status(&self) -> SyncStatus {
        let state = self.state();
        let present: HashSet<String> = self.folders().into_iter().collect();
        let listed = |wanted: fn(&Synced, bool) -> bool| {
            state
                .meetings
                .iter()
                .filter(|(_, synced)| wanted(synced, present.contains(&synced.folder)))
                .map(|(id, synced)| SyncedMeeting {
                    sync_id: id.clone(),
                    title: synced.title.clone(),
                })
                .collect()
        };
        SyncStatus {
            signed_in: state.signed_in(),
            enabled: state.enabled,
            email: state.email.clone(),
            server: state.server().to_owned(),
            last_synced_at: state.last_synced_at,
            paused: state.paused.clone(),
            missing: if self.archive.root().is_dir() {
                listed(|synced, present| {
                    !present && synced.tombstone.is_none() && !synced.parts.is_empty()
                })
            } else {
                Vec::new()
            },
            refused: listed(|synced, present| present && synced.refused),
            ai_apps: state.ai_apps.clone(),
        }
    }

    /// Chooses the server to sync with. Only while signed out, so an account never changes servers.
    pub fn set_server(&self, server: &str) -> Result<()> {
        let mut state = self.state();
        if state.signed_in() {
            return Err(SiftError::Sync("Sign out of sync before changing the server.".into()));
        }
        let server = server.trim().trim_end_matches('/');
        let local = ["http://localhost", "http://127.0.0.1"]
            .iter()
            .any(|prefix| server == *prefix || server.starts_with(&format!("{prefix}:")));
        if !server.is_empty() && !server.starts_with("https://") && !local {
            return Err(SiftError::Sync("A sync server's address starts with https://".into()));
        }
        state.server =
            if server == state::DEFAULT_SERVER { String::new() } else { server.to_owned() };
        state.save(&self.state_path)
    }

    pub fn begin_connect(&self, device_name: &str) -> ConnectRequest {
        let mut secret = [0u8; 32];
        getrandom::fill(&mut secret).expect("the system random source is unavailable");
        let verifier = URL_SAFE_NO_PAD.encode(secret);
        let challenge = URL_SAFE_NO_PAD.encode(Sha256::digest(verifier.as_bytes()));
        let url = format!(
            "{}/devices/connect?name={}&challenge={challenge}",
            self.state().server(),
            percent_encode(device_name)
        );
        ConnectRequest { url, verifier }
    }

    /// Finishes signing in and returns this Mac's token, for the app to keep in the Keychain.
    pub fn finish_connect(&self, code: &str, verifier: &str) -> Result<String> {
        let (token, account) = Client::exchange(self.state().server(), code, verifier)?;
        self.update(|state| {
            if state.account_id.as_deref().is_some_and(|id| id != account.id) {
                state.meetings.clear();
                state.pending_deletes.clear();
            }
            state.account_id = Some(account.id);
            state.email = Some(account.email);
            state.paused = None;
        })?;
        Ok(token)
    }

    pub fn has_key(&self, token: &str) -> Result<bool> {
        Ok(self.client(token).key()?.is_some())
    }

    /// Makes the account's key and seals it under a new passphrase. Returns the key.
    pub fn create_key(&self, token: &str, passphrase: &str) -> Result<Vec<u8>> {
        let client = self.client(token);
        if client.key()?.is_some() {
            return Err(SiftError::Sync(
                "This account already has a passphrase. Enter it to unlock sync.".into(),
            ));
        }
        let key = MasterKey::generate();
        let wrap = sift_seal::wrap_master_key(&key, passphrase, 1).map_err(seal_error)?;
        client.put_key(&serde_json::to_string(&wrap).expect("a key wrap is plain data"))?;
        self.unlocked(1)?;
        Ok(key.as_bytes().to_vec())
    }

    /// Opens the account's key with its passphrase. Returns the key.
    pub fn unlock(&self, token: &str, passphrase: &str) -> Result<Vec<u8>> {
        let wrap = self.client(token).key()?.ok_or_else(|| {
            SiftError::Sync(
                "This account has no passphrase yet. Choose one to turn on sync.".into(),
            )
        })?;
        let wrap: KeyWrap = serde_json::from_str(&wrap)
            .map_err(|_| SiftError::Sync("The sync server sent a key Sift can't read.".into()))?;
        let key = sift_seal::unwrap_master_key(&wrap, passphrase).map_err(seal_error)?;
        self.unlocked(wrap.generation)?;
        Ok(key.as_bytes().to_vec())
    }

    /// Seals the key this Mac already holds under a new passphrase. The old one is not needed.
    pub fn change_passphrase(&self, token: &str, key: &[u8], passphrase: &str) -> Result<()> {
        let key = MasterKey::from_bytes(key).map_err(seal_error)?;
        let generation = self.state().generation.max(1);
        let wrap = sift_seal::wrap_master_key(&key, passphrase, generation).map_err(seal_error)?;
        self.client(token).put_key(&serde_json::to_string(&wrap).expect("a key wrap is plain data"))
    }

    fn unlocked(&self, generation: u32) -> Result<()> {
        let root = self.archive.root().to_owned();
        self.update(|state| {
            state.generation = generation;
            state.enabled = true;
            state.paused = None;
            state.notes_dir = Some(root);
        })
    }

    /// Turning sync off stops pushing. What is on the web stays there.
    pub fn set_enabled(&self, enabled: bool) -> Result<()> {
        let root = self.archive.root().to_owned();
        self.update(|state| {
            state.enabled = enabled && state.signed_in();
            if state.enabled {
                // Turning sync back on is how the owner confirms a notes folder that moved.
                state.notes_dir = Some(root);
                state.paused = None;
            }
        })
    }

    /// Forgets the account on this Mac. The web copy and the notes are untouched.
    pub fn disconnect(&self) -> Result<()> {
        self.update(|state| {
            *state = State { server: std::mem::take(&mut state.server), ..State::default() }
        })
    }

    /// Records that Sift is deleting a meeting, so the next sync deletes it on the web too.
    /// Call it before the folder goes, while its `sync_id` can still be read.
    pub fn mark_deleted(&self, folder: &str) -> Result<()> {
        let on_disk = self.archive.sync_id(folder);
        self.update(|state| {
            let id = on_disk.or_else(|| {
                state
                    .meetings
                    .iter()
                    .find(|(_, synced)| synced.folder == folder)
                    .map(|(id, _)| id.clone())
            });
            if let Some(id) = id.filter(|id| state.meetings.contains_key(id))
                && !state.pending_deletes.contains(&id)
            {
                state.pending_deletes.push(id);
            }
        })
    }

    /// Deletes a meeting on the web that is no longer on this Mac.
    pub fn remove_from_web(&self, token: &str, sync_id: &str) -> Result<()> {
        let version = self.client(token).delete(sync_id)?;
        self.update(|state| {
            if let Some(synced) = state.meetings.get_mut(sync_id) {
                synced.tombstone = Some(version);
                synced.parts.clear();
            }
        })
    }

    /// Lets the next sync bring back a meeting that another Mac deleted on the web.
    pub fn sync_again(&self, token: &str, sync_id: &str) -> Result<()> {
        let tombstone = self.client(token).tombstone(sync_id)?;
        self.update(|state| {
            if let Some(synced) = state.meetings.get_mut(sync_id) {
                synced.tombstone = tombstone;
                synced.refused = false;
                synced.parts.clear();
            }
        })
    }

    /// Pushes whatever changed since the last run.
    pub fn run(&self, token: &str, key: &[u8]) -> Result<SyncReport> {
        let _running = RUNNING.lock().held();
        let state = self.state();
        let mut report = SyncReport::default();
        if !state.enabled || !state.signed_in() {
            return Ok(report);
        }
        let key = MasterKey::from_bytes(key).map_err(seal_error)?;

        let root = self.archive.root().to_owned();
        if !root.is_dir() {
            return self.pause(
                "Sift can't find your notes folder, so sync is paused. Nothing was deleted.",
            );
        }
        if state.notes_dir.as_deref().is_some_and(|synced| synced != root)
            && !state.meetings.is_empty()
        {
            return self.pause(
                "Your notes folder changed, so sync is paused. Turn sync off and on again to sync the new folder. Nothing was deleted.",
            );
        }

        let client = self.client(token);
        let account = client.account()?;
        if state.account_id.as_deref() != Some(account.id.as_str()) {
            return self
                .pause("This Mac is signed in to a different account. Sign in again to sync.");
        }
        if account.generation.is_some_and(|server| server > state.generation) {
            return self
                .pause("Your sync key changed on another device. Enter your passphrase again.");
        }
        let ai_apps = account.ai_apps.clone();
        self.update(|state| {
            state.notes_dir = Some(root);
            state.paused = None;
            state.ai_apps = ai_apps;
        })?;

        let folders = self.by_sync_id(&state);

        for id in self.state().pending_deletes {
            let back = folders.iter().find(|(found, _)| *found == id);
            if back.is_some_and(|(_, folder)| self.archive.resolve(folder).is_ok()) {
                // The folder is back, so the deletion was undone before it was ever sent.
                self.update(|state| state.pending_deletes.retain(|pending| *pending != id))?;
                continue;
            }
            match client.delete(&id) {
                Ok(version) => {
                    self.update(|state| {
                        state.pending_deletes.retain(|pending| *pending != id);
                        if let Some(synced) = state.meetings.get_mut(&id) {
                            synced.tombstone = Some(version);
                            synced.parts.clear();
                        }
                    })?;
                    report.deleted += 1;
                }
                Err(_) => report.failed += 1,
            }
        }

        for (id, folder) in folders {
            // Read again each time: the owner may have turned sync off, signed out or
            // deleted this meeting since the run began.
            let now = self.state();
            if !now.enabled || now.account_id.as_deref() != Some(account.id.as_str()) {
                break;
            }
            if now.pending_deletes.contains(&id) {
                continue;
            }
            let Some(scanned) = scan::scan(&self.archive, &folder) else { continue };
            let mut synced = now.meetings.get(&id).cloned().unwrap_or_default();
            synced.folder = folder;
            synced.title = scanned.title;

            let mut stop = None;
            let ctx = |part| ItemContext { account: &account.id, meeting: &id, part };
            for (part, text) in scanned.parts.iter().filter(|_| !synced.refused) {
                let hash = scan::hash(text);
                let known = synced.parts.get(*part);
                if synced.tombstone.is_none() && known.is_some_and(|pushed| pushed.hash == hash) {
                    continue;
                }
                let sealed = sift_seal::seal_item(&key, &ctx(part), text.as_bytes());
                let mut seen =
                    known.map(|pushed| pushed.version).filter(|_| synced.tombstone.is_none());
                let push =
                    |seen| client.push(&id, part, &sealed, now.generation, seen, synced.tombstone);
                let mut outcome = push(seen);
                if let Ok(Push::Stale { version }) = outcome {
                    seen = (version > 0).then_some(version);
                    outcome = push(seen);
                }
                match outcome {
                    Ok(Push::Stored { version }) => {
                        synced.tombstone = None;
                        synced.parts.insert((*part).to_owned(), state::Pushed { hash, version });
                        report.pushed += 1;
                    }
                    Ok(Push::Deleted { .. }) => {
                        synced.refused = true;
                        break;
                    }
                    Ok(Push::TooLarge) => report.failed += 1,
                    Ok(Push::KeyOutOfDate) => {
                        stop = Some(Some(
                            "Your sync key changed on another device. Enter your passphrase again.",
                        ));
                        break;
                    }
                    Ok(Push::Full) => {
                        stop = Some(Some(
                            "Your sync account is full. Remove meetings from the web to make room.",
                        ));
                        break;
                    }
                    // Nothing more will get through for now, so stop asking.
                    Ok(Push::Busy) | Ok(Push::Stale { .. }) | Err(_) => {
                        report.failed += 1;
                        stop = Some(None);
                        break;
                    }
                }
            }
            self.update(|state| state.meetings.insert(id, synced))?;
            match stop {
                Some(Some(why)) => return self.pause(why),
                Some(None) => break,
                None => {}
            }
        }

        if report.failed == 0 {
            self.update(|state| {
                state.last_synced_at = Some(jiff::Timestamp::now().as_millisecond())
            })?;
        }
        Ok(report)
    }

    /// Changes the saved state in one step, so a sync that is running and something the
    /// owner does at the same time never overwrite each other.
    fn update<T>(&self, change: impl FnOnce(&mut State) -> T) -> Result<T> {
        let _guard = STATE.lock().held();
        let mut state = self.state();
        let out = change(&mut state);
        state.save(&self.state_path)?;
        Ok(out)
    }

    fn pause(&self, why: &str) -> Result<SyncReport> {
        self.update(|state| state.paused = Some(why.to_owned()))?;
        Ok(SyncReport::default())
    }

    fn folders(&self) -> Vec<String> {
        self.archive
            .list()
            .map(|all| all.into_iter().map(|m| m.folder).collect())
            .unwrap_or_default()
    }

    /// Every meeting folder with its sync ID, giving one to any meeting that has none.
    /// A folder copied in Finder carries its original's ID; the copy gets a new one.
    fn by_sync_id(&self, state: &State) -> Vec<(String, String)> {
        let mut folders = self.folders();
        // A folder the state already knows goes first, so it keeps the ID when a copy shares it.
        folders
            .sort_by_key(|folder| !state.meetings.values().any(|synced| synced.folder == *folder));
        let mut seen = HashSet::new();
        let mut out = Vec::new();
        for folder in folders {
            // A folder someone made by hand may have no notes file, and sync never creates one.
            if !self.archive.has_notes(&folder) {
                continue;
            }
            let id = match self
                .archive
                .sync_id(&folder)
                .filter(|id| is_uuid(id) && !seen.contains(id))
            {
                Some(id) => id,
                None => {
                    let id = uuid::Uuid::new_v4().to_string();
                    if self.archive.set_sync_id(&folder, &id).is_err() {
                        continue;
                    }
                    id
                }
            };
            seen.insert(id.clone());
            out.push((id, folder));
        }
        out
    }

    fn client(&self, token: &str) -> Client {
        Client::new(self.state().server(), token)
    }
}

fn is_uuid(text: &str) -> bool {
    uuid::Uuid::parse_str(text).is_ok()
}

fn seal_error(error: sift_seal::Error) -> SiftError {
    SiftError::Sync(
        match error {
            sift_seal::Error::WrongPassphrase => {
                "That passphrase isn't right. Check it and try again."
            }
            sift_seal::Error::PassphraseTooShort => "A passphrase needs at least 4 characters.",
            _ => "Sift couldn't read the sync key. Enter your passphrase again.",
        }
        .into(),
    )
}

fn percent_encode(text: &str) -> String {
    text.bytes()
        .map(|byte| match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                (byte as char).to_string()
            }
            _ => format!("%{byte:02X}"),
        })
        .collect()
}

#[uniffi::export]
impl Engine {
    pub fn sync_status(&self) -> SyncStatus {
        self.sync().status()
    }

    pub fn sync_set_server(&self, server: String) -> Result<()> {
        self.sync().set_server(&server)
    }

    pub fn sync_begin_connect(&self, device_name: String) -> ConnectRequest {
        self.sync().begin_connect(&device_name)
    }

    pub fn sync_finish_connect(&self, code: String, verifier: String) -> Result<String> {
        self.sync().finish_connect(&code, &verifier)
    }

    pub fn sync_has_key(&self, token: String) -> Result<bool> {
        self.sync().has_key(&token)
    }

    pub fn sync_create_key(&self, token: String, passphrase: String) -> Result<Vec<u8>> {
        self.sync().create_key(&token, &passphrase)
    }

    pub fn sync_unlock(&self, token: String, passphrase: String) -> Result<Vec<u8>> {
        self.sync().unlock(&token, &passphrase)
    }

    pub fn sync_change_passphrase(
        &self,
        token: String,
        master_key: Vec<u8>,
        passphrase: String,
    ) -> Result<()> {
        self.sync().change_passphrase(&token, &master_key, &passphrase)
    }

    pub fn sync_now(&self, token: String, master_key: Vec<u8>) -> Result<SyncReport> {
        self.sync().run(&token, &master_key)
    }

    pub fn sync_mark_deleted(&self, folder: String) -> Result<()> {
        self.sync().mark_deleted(&folder)
    }

    pub fn sync_remove_from_web(&self, token: String, sync_id: String) -> Result<()> {
        self.sync().remove_from_web(&token, &sync_id)
    }

    pub fn sync_again(&self, token: String, sync_id: String) -> Result<()> {
        self.sync().sync_again(&token, &sync_id)
    }

    pub fn sync_set_enabled(&self, enabled: bool) -> Result<()> {
        self.sync().set_enabled(enabled)
    }

    pub fn sync_disconnect(&self) -> Result<()> {
        self.sync().disconnect()
    }
}

impl Engine {
    fn sync(&self) -> Sync {
        Sync::new(self.data_file("sync.json"), self.archive())
    }
}

#[cfg(test)]
mod tests;
