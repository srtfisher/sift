use super::state::State;
use super::*;
use crate::archive::{NOTES, NewMeeting};
use base64::engine::general_purpose::STANDARD;
use serde_json::{Value, json};
use std::collections::HashMap;
use std::sync::Arc;
use tempfile::TempDir;

const TOKEN: &str = "device-token";
const PASSPHRASE: &str = "correct horse battery";
const ACCOUNT: &str = "0190a3c2-0000-7000-8000-000000000001";

#[derive(Default)]
struct Stored {
    version: u32,
    deleted: bool,
    parts: HashMap<String, (u32, Vec<u8>)>,
}

#[derive(Default)]
struct Model {
    key: Option<Value>,
    meetings: HashMap<String, Stored>,
    /// Every request body, to check that nothing readable is ever sent.
    bodies: Vec<String>,
    puts: u32,
    offline: bool,
    ai_apps: Vec<&'static str>,
    /// Answers 429 to every push after this many.
    busy_after: Option<u32>,
    /// A part name the server calls too large.
    too_large: Option<&'static str>,
    /// Run once, during the first push, to stand in for something the owner does mid-sync.
    during_first_push: Option<Box<dyn FnOnce() + Send>>,
}

/// A stand-in for the sync server that follows the same rules for versions and tombstones.
struct Server {
    url: String,
    model: Arc<Mutex<Model>>,
}

impl Server {
    fn start() -> Self {
        let http = tiny_http::Server::http("127.0.0.1:0").unwrap();
        let url = format!("http://{}", http.server_addr().to_ip().unwrap());
        let model = Arc::new(Mutex::new(Model::default()));
        let shared = model.clone();
        std::thread::spawn(move || {
            for mut request in http.incoming_requests() {
                let mut body = String::new();
                request.as_reader().read_to_string(&mut body).unwrap();
                let header = |name: &str| {
                    request
                        .headers()
                        .iter()
                        .find(|h| h.field.as_str().as_str().eq_ignore_ascii_case(name))
                        .map(|h| h.value.as_str().to_owned())
                };
                let (status, answer) = shared.lock().unwrap().answer(
                    request.method().as_str(),
                    request.url(),
                    &body,
                    header("If-Match"),
                    header("X-Sift-Revive"),
                );
                let response =
                    tiny_http::Response::from_string(answer.to_string()).with_status_code(status);
                let _ = request.respond(response);
            }
        });
        Self { url, model }
    }

    fn model(&self) -> std::sync::MutexGuard<'_, Model> {
        self.model.lock().unwrap()
    }
}

impl Model {
    fn answer(
        &mut self,
        method: &str,
        url: &str,
        body: &str,
        if_match: Option<String>,
        revive: Option<String>,
    ) -> (u16, Value) {
        if self.offline {
            return (503, Value::Null);
        }
        self.bodies.push(body.to_owned());
        let path: Vec<&str> = url.trim_start_matches("/api/v1/").split('/').collect();
        let sent: Value = serde_json::from_str(body).unwrap_or(Value::Null);
        match (method, path.as_slice()) {
            ("GET", ["account"]) => (
                200,
                json!({ "id": ACCOUNT, "email": "priya@example.com", "generation": self.key.as_ref().map(|k| k["generation"].clone()), "ai_apps": self.ai_apps }),
            ),
            ("GET", ["key"]) => self.key.clone().map_or((404, Value::Null), |key| (200, key)),
            ("PUT", ["key"]) => {
                self.key = Some(sent);
                (204, Value::Null)
            }
            ("GET", ["items"]) => {
                let meetings: Vec<Value> = self
                    .meetings
                    .iter()
                    .map(|(id, m)| json!({ "id": id, "version": m.version, "deleted_at": m.deleted.then_some("then") }))
                    .collect();
                (200, json!({ "meetings": meetings }))
            }
            ("PUT", ["items", meeting, part]) => {
                self.puts += 1;
                if let Some(action) = self.during_first_push.take() {
                    action();
                }
                if self.busy_after.is_some_and(|limit| self.puts > limit) {
                    return (429, Value::Null);
                }
                if self.too_large == Some(*part) {
                    return (413, Value::Null);
                }
                let stored = self
                    .meetings
                    .entry((*meeting).to_owned())
                    .or_insert_with(|| Stored { version: 1, ..Stored::default() });
                if stored.deleted {
                    if revive != Some(stored.version.to_string()) {
                        return (410, json!({ "meeting_version": stored.version }));
                    }
                    stored.deleted = false;
                    stored.version += 1;
                }
                let current = stored.parts.get(*part).map_or(0, |(version, _)| *version);
                let expected = if current == 0 { "*".to_owned() } else { current.to_string() };
                if if_match != Some(expected) {
                    return (412, json!({ "version": current }));
                }
                let sealed = STANDARD.decode(sent["sealed"].as_str().unwrap()).unwrap();
                stored.parts.insert((*part).to_owned(), (current + 1, sealed));
                (200, json!({ "version": current + 1, "meeting_version": stored.version }))
            }
            ("DELETE", ["items", meeting]) => {
                let stored = self.meetings.entry((*meeting).to_owned()).or_default();
                if !stored.deleted {
                    stored.deleted = true;
                    stored.version += 1;
                    stored.parts.clear();
                }
                (200, json!({ "meeting_version": stored.version }))
            }
            _ => (404, Value::Null),
        }
    }
}

struct Mac {
    _dir: TempDir,
    archive: Archive,
    sync: Sync,
    key: Vec<u8>,
    state_path: PathBuf,
}

impl Mac {
    /// A Mac that has signed in to the server and chosen a passphrase.
    fn syncing(server: &Server) -> Self {
        let dir = TempDir::new().unwrap();
        let archive = Archive::new(&dir.path().join("notes"));
        let state_path = dir.path().join("data/sync.json");
        State {
            server: server.url.clone(),
            account_id: Some(ACCOUNT.into()),
            email: Some("priya@example.com".into()),
            ..State::default()
        }
        .save(&state_path)
        .unwrap();
        let sync = Sync::new(state_path.clone(), archive.clone());
        let key = if server.model().key.is_some() {
            sync.unlock(TOKEN, PASSPHRASE).unwrap()
        } else {
            fast_key(server, &sync)
        };
        Self { _dir: dir, archive, sync, key, state_path }
    }

    fn meeting(&self, id: &str, title: &str, notes: &str) -> String {
        self.archive
            .create(&NewMeeting {
                id,
                title,
                started_at: "2026-12-22T14:00:00Z".parse().unwrap(),
                ended_at: Some("2026-12-22T14:32:00Z".parse().unwrap()),
                app: Some("Zoom"),
                attendees: &["Priya Shah <priya@example.com>".into()],
                location: None,
                event_link: None,
                tags: &["northwind".into()],
                notes,
                transcript: "**Priya Shah** 0:08\nAre we still on for Friday?\n",
                jottings: "ask about the walrus budget",
            })
            .unwrap()
    }

    fn run(&self) -> SyncReport {
        self.sync.run(TOKEN, &self.key).unwrap()
    }

    fn state(&self) -> State {
        State::load(&self.state_path)
    }
}

/// Sets up the account's key with a quick setting, so tests don't each spend a second on Argon2.
fn fast_key(server: &Server, sync: &Sync) -> Vec<u8> {
    let key = MasterKey::generate();
    let kdf = sift_seal::KdfParams { mem_kib: 64, passes: 1, lanes: 1 };
    let wrap = sift_seal::wrap_master_key_with(&key, PASSPHRASE, 1, kdf).unwrap();
    server.model().key = Some(serde_json::to_value(&wrap).unwrap());
    sync.unlock(TOKEN, PASSPHRASE).unwrap()
}

fn open(server: &Server, key: &[u8], meeting: &str, part: &str) -> String {
    let sealed = server.model().meetings[meeting].parts[part].1.clone();
    let key = MasterKey::from_bytes(key).unwrap();
    let ctx = ItemContext { account: ACCOUNT, meeting, part };
    String::from_utf8(sift_seal::open_item(&key, &ctx, &sealed).unwrap()).unwrap()
}

fn only_id(mac: &Mac) -> String {
    mac.state().meetings.keys().next().unwrap().clone()
}

#[test]
fn first_sync_assigns_a_sync_id_and_pushes_four_parts() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    let folder = mac.meeting(
        "a",
        "Northwind website launch",
        "The launch moves to Friday.\n\n## Your action items\n\n- [ ] Send the budget\n",
    );

    assert_eq!(mac.run(), SyncReport { pushed: 4, deleted: 0, failed: 0 });

    let id = mac.archive.sync_id(&folder).expect("a sync_id was written to the notes");
    assert!(is_uuid(&id));
    assert_eq!(only_id(&mac), id);
    assert_eq!(
        open(&server, &mac.key, &id, "notes"),
        "The launch moves to Friday.\n\n## Your action items\n\n- [ ] Send the budget\n"
    );
    assert!(open(&server, &mac.key, &id, "transcript").contains("Are we still on for Friday?"));
    assert_eq!(open(&server, &mac.key, &id, "my-notes").trim(), "ask about the walrus budget");
    let meta: Value = serde_json::from_str(&open(&server, &mac.key, &id, "meta")).unwrap();
    assert_eq!(meta["title"], "Northwind website launch");
    assert_eq!(meta["duration_minutes"], 32);
    assert_eq!(meta["app"], "Zoom");
    assert_eq!(meta["tags"], json!(["northwind"]));
    assert_eq!(meta["attendees"], json!([{ "name": "Priya Shah", "email": "priya@example.com" }]));
    assert_eq!(meta["has_open_items"], true);
    assert_eq!(meta["snippet"], "The launch moves to Friday.");
    assert!(mac.state().last_synced_at.is_some());
}

#[test]
fn the_server_only_ever_receives_sealed_bytes() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    mac.meeting("a", "Northwind website launch", "The launch moves to Friday.\n");

    mac.run();

    let model = server.model();
    assert!(model.bodies.iter().any(|body| body.contains("sealed")));
    for body in &model.bodies {
        for secret in ["Northwind", "Friday", "walrus", "Priya", "northwind", PASSPHRASE] {
            assert!(!body.contains(secret), "a request contained {secret:?}");
        }
    }
}

#[test]
fn an_unchanged_meeting_pushes_nothing() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    mac.meeting("a", "Weekly sync", "Notes.\n");
    mac.run();
    let before = server.model().puts;

    assert_eq!(mac.run(), SyncReport::default());

    assert_eq!(server.model().puts, before);
}

#[test]
fn editing_notes_pushes_only_the_notes_part() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    let folder = mac.meeting("a", "Weekly sync", "## Decisions\n\n- Ship it\n");
    mac.run();
    let id = only_id(&mac);

    let revision = mac.archive.read(&folder).unwrap().revision;
    mac.archive.write(&folder, "## Decisions\n\n- Ship it on Friday\n", &revision).unwrap();

    assert_eq!(mac.run().pushed, 1);
    assert_eq!(open(&server, &mac.key, &id, "notes"), "## Decisions\n\n- Ship it on Friday\n");
    assert_eq!(server.model().meetings[&id].parts["notes"].0, 2);
    assert_eq!(server.model().meetings[&id].parts["transcript"].0, 1);
    assert_eq!(mac.archive.sync_id(&folder).unwrap(), id, "sync_id survives a notes save");
}

#[test]
fn changing_tags_pushes_only_meta() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    let folder = mac.meeting("a", "Weekly sync", "Notes.\n");
    mac.run();
    let id = only_id(&mac);

    mac.archive.set_tags(&folder, &["planning".into()]).unwrap();

    assert_eq!(mac.run().pushed, 1);
    let meta: Value = serde_json::from_str(&open(&server, &mac.key, &id, "meta")).unwrap();
    assert_eq!(meta["tags"], json!(["planning"]));
    assert_eq!(mac.archive.sync_id(&folder).unwrap(), id, "sync_id survives a tag edit");
}

#[test]
fn a_trashed_meeting_is_deleted_on_the_web_and_undo_pushes_it_with_the_tombstone_version() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    let folder = mac.meeting("a", "Weekly sync", "Notes.\n");
    mac.run();
    let id = only_id(&mac);
    let dir = mac.archive.resolve(&folder).unwrap();
    let trash = mac.archive.root().with_file_name("trashed");

    mac.sync.mark_deleted(&folder).unwrap();
    std::fs::rename(&dir, &trash).unwrap();
    assert_eq!(mac.run(), SyncReport { pushed: 0, deleted: 1, failed: 0 });
    assert!(server.model().meetings[&id].deleted);
    assert!(
        mac.sync.status().missing.is_empty(),
        "a meeting Sift deleted is not reported as missing"
    );

    std::fs::rename(&trash, &dir).unwrap();
    assert_eq!(mac.run().pushed, 4);
    assert!(!server.model().meetings[&id].deleted);
    assert_eq!(open(&server, &mac.key, &id, "notes"), "Notes.\n");
    assert_eq!(mac.run(), SyncReport::default());
}

#[test]
fn an_undo_before_the_delete_was_sent_cancels_it() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    let folder = mac.meeting("a", "Weekly sync", "Notes.\n");
    mac.run();
    let id = only_id(&mac);

    mac.sync.mark_deleted(&folder).unwrap();

    assert_eq!(mac.run(), SyncReport::default());
    assert!(!server.model().meetings[&id].deleted);
    assert!(mac.state().pending_deletes.is_empty());
}

#[test]
fn a_refused_push_is_reported_as_needing_a_choice() {
    let server = Server::start();
    let first = Mac::syncing(&server);
    let folder = first.meeting("a", "Weekly sync", "Notes.\n");
    first.run();
    let id = only_id(&first);

    // A second Mac has the same meeting, and the first deletes it.
    let second = Mac::syncing(&server);
    let copy = second.meeting("a", "Weekly sync", "Notes, edited on the second Mac.\n");
    second.archive.set_sync_id(&copy, &id).unwrap();
    first.sync.mark_deleted(&folder).unwrap();
    std::fs::remove_dir_all(first.archive.resolve(&folder).unwrap()).unwrap();
    first.run();

    assert_eq!(second.run().pushed, 0);
    assert!(server.model().meetings[&id].deleted, "the meeting stays deleted");
    assert_eq!(
        second.sync.status().refused,
        vec![SyncedMeeting { sync_id: id.clone(), title: "Weekly sync".into() }]
    );
    assert_eq!(second.run().pushed, 0, "it is not retried until the owner chooses");

    second.sync.sync_again(TOKEN, &id).unwrap();
    assert_eq!(second.run().pushed, 4);
    assert!(second.sync.status().refused.is_empty());
    assert_eq!(open(&server, &second.key, &id, "notes"), "Notes, edited on the second Mac.\n");
}

#[test]
fn a_folder_removed_outside_sift_is_listed_as_missing_and_not_deleted() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    let folder = mac.meeting("a", "Weekly sync", "Notes.\n");
    mac.meeting("b", "Kept", "Notes.\n");
    mac.run();
    let id = mac.archive.sync_id(&folder).unwrap();

    std::fs::remove_dir_all(mac.archive.resolve(&folder).unwrap()).unwrap();
    assert_eq!(mac.run(), SyncReport::default());

    assert!(!server.model().meetings[&id].deleted);
    assert_eq!(
        mac.sync.status().missing,
        vec![SyncedMeeting { sync_id: id.clone(), title: "Weekly sync".into() }]
    );

    mac.sync.remove_from_web(TOKEN, &id).unwrap();
    assert!(server.model().meetings[&id].deleted);
    assert!(mac.sync.status().missing.is_empty());
}

#[test]
fn a_missing_notes_folder_pauses_sync_and_deletes_nothing() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    mac.meeting("a", "Weekly sync", "Notes.\n");
    mac.run();
    let id = only_id(&mac);
    let root = mac.archive.root().to_owned();

    std::fs::rename(&root, root.with_file_name("moved")).unwrap();

    assert_eq!(mac.run(), SyncReport::default());
    let status = mac.sync.status();
    assert!(status.paused.unwrap().contains("can't find your notes folder"));
    assert!(status.missing.is_empty(), "nothing is offered for removal while the folder is gone");
    assert!(!server.model().meetings[&id].deleted);
    assert_eq!(server.model().meetings[&id].parts.len(), 4);
}

#[test]
fn a_changed_notes_folder_pauses_sync_until_it_is_turned_on_again() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    mac.meeting("a", "Weekly sync", "Notes.\n");
    mac.run();

    let elsewhere = Archive::new(&mac.archive.root().with_file_name("elsewhere"));
    std::fs::create_dir_all(elsewhere.root()).unwrap();
    let moved = Sync::new(mac.state_path.clone(), elsewhere);

    assert_eq!(moved.run(TOKEN, &mac.key).unwrap(), SyncReport::default());
    assert!(moved.status().paused.unwrap().contains("notes folder changed"));
    assert_eq!(server.model().meetings.values().filter(|m| m.deleted).count(), 0);

    moved.set_enabled(true).unwrap();
    assert!(moved.status().paused.is_none());
}

#[test]
fn a_finder_copy_gets_its_own_sync_id() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    let folder = mac.meeting("a", "Weekly sync", "Notes.\n");
    mac.run();
    let id = mac.archive.sync_id(&folder).unwrap();

    let original = mac.archive.resolve(&folder).unwrap();
    let copy = original.with_file_name(format!("{folder} copy"));
    std::fs::create_dir(&copy).unwrap();
    std::fs::copy(original.join(NOTES), copy.join(NOTES)).unwrap();

    assert_eq!(mac.run().pushed, 2);

    assert_eq!(mac.archive.sync_id(&folder).unwrap(), id, "the original keeps its ID");
    let copied = mac.archive.sync_id(&format!("{folder} copy")).unwrap();
    assert_ne!(copied, id);
    assert_eq!(server.model().meetings.len(), 2);
}

#[test]
fn a_failed_push_leaves_state_unchanged_and_is_retried() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    mac.meeting("a", "Weekly sync", "Notes.\n");
    mac.run();
    let before = mac.state();

    server.model().offline = true;
    assert!(mac.sync.run(TOKEN, &mac.key).is_err());
    assert_eq!(mac.state(), before);

    server.model().offline = false;
    assert_eq!(mac.run(), SyncReport::default());
}

#[test]
fn a_stale_version_is_retried_once_with_the_servers() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    let folder = mac.meeting("a", "Weekly sync", "## Decisions\n\n- Old\n");
    mac.run();
    let id = only_id(&mac);

    // Another Mac pushed the notes in the meantime.
    server.model().meetings.get_mut(&id).unwrap().parts.get_mut("notes").unwrap().0 = 5;
    let revision = mac.archive.read(&folder).unwrap().revision;
    mac.archive.write(&folder, "## Decisions\n\n- Newer\n", &revision).unwrap();

    assert_eq!(mac.run(), SyncReport { pushed: 1, deleted: 0, failed: 0 });
    assert_eq!(server.model().meetings[&id].parts["notes"].0, 6);
    assert_eq!(open(&server, &mac.key, &id, "notes"), "## Decisions\n\n- Newer\n");
}

#[test]
fn a_newer_key_on_the_server_pauses_sync() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    mac.meeting("a", "Weekly sync", "Notes.\n");

    server.model().key.as_mut().unwrap()["generation"] = json!(2);

    assert_eq!(mac.run(), SyncReport::default());
    assert!(mac.sync.status().paused.unwrap().contains("Enter your passphrase again"));
    assert_eq!(server.model().puts, 0);
}

#[test]
fn sync_that_is_off_or_signed_out_does_nothing() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    mac.meeting("a", "Weekly sync", "Notes.\n");

    mac.sync.set_enabled(false).unwrap();
    assert_eq!(mac.run(), SyncReport::default());
    assert_eq!(server.model().puts, 0);

    mac.sync.disconnect().unwrap();
    assert!(!mac.sync.status().signed_in);
    assert_eq!(mac.sync.status().server, server.url, "the chosen server is kept");
    assert_eq!(mac.run(), SyncReport::default());
}

#[test]
fn a_key_is_created_once_and_opened_with_its_passphrase() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    server.model().key = None;

    let key = mac.sync.create_key(TOKEN, PASSPHRASE).unwrap();
    assert_eq!(key.len(), 32);
    assert!(mac.sync.has_key(TOKEN).unwrap());
    assert!(mac.sync.create_key(TOKEN, PASSPHRASE).is_err(), "a second key is never made");

    assert_eq!(mac.sync.unlock(TOKEN, PASSPHRASE).unwrap(), key);
    let wrong = mac.sync.unlock(TOKEN, "not the passphrase").unwrap_err().to_string();
    assert_eq!(wrong, "That passphrase isn't right. Check it and try again.");

    mac.sync.change_passphrase(TOKEN, &key, "a brand new passphrase").unwrap();
    assert_eq!(mac.sync.unlock(TOKEN, "a brand new passphrase").unwrap(), key);
    assert!(mac.sync.unlock(TOKEN, PASSPHRASE).is_err());
    assert!(mac.sync.change_passphrase(TOKEN, &key, "abc").is_err());
}

#[test]
fn the_server_address_can_only_change_while_signed_out() {
    let dir = TempDir::new().unwrap();
    let sync = Sync::new(dir.path().join("sync.json"), Archive::new(&dir.path().join("notes")));

    assert_eq!(sync.status().server, "https://siftnotes.xyz");
    sync.set_server("https://notes.example.org/").unwrap();
    assert_eq!(sync.status().server, "https://notes.example.org");
    sync.set_server("http://127.0.0.1:8000").unwrap();
    assert!(
        sync.set_server("http://notes.example.org").is_err(),
        "plain http is only for this Mac"
    );
    sync.set_server("").unwrap();
    assert_eq!(sync.status().server, "https://siftnotes.xyz");

    let mut state = State::load(&dir.path().join("sync.json"));
    state.account_id = Some(ACCOUNT.into());
    state.save(&dir.path().join("sync.json")).unwrap();
    assert!(sync.set_server("https://other.example.org").is_err());
}

#[test]
fn the_connect_link_carries_a_challenge_for_its_verifier() {
    let dir = TempDir::new().unwrap();
    let sync = Sync::new(dir.path().join("sync.json"), Archive::new(&dir.path().join("notes")));

    let request = sync.begin_connect("Priya’s MacBook Pro");

    let challenge = URL_SAFE_NO_PAD.encode(Sha256::digest(request.verifier.as_bytes()));
    assert_eq!(request.verifier.len(), 43);
    assert_eq!(
        request.url,
        format!(
            "https://siftnotes.xyz/devices/connect?name=Priya%E2%80%99s%20MacBook%20Pro&challenge={challenge}"
        )
    );
    assert_ne!(sync.begin_connect("Mac").verifier, request.verifier);
}

#[test]
fn turning_sync_off_during_a_run_stops_it_and_stays_off() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    for id in ["a", "b", "c"] {
        mac.meeting(id, &format!("Meeting {id}"), "Notes.\n");
    }
    let owner = Sync::new(mac.state_path.clone(), mac.archive.clone());
    server.model().during_first_push = Some(Box::new(move || owner.set_enabled(false).unwrap()));

    let report = mac.run();

    assert!(report.pushed <= 4, "the run stopped after the meeting it was on");
    assert!(!mac.state().enabled, "the owner's choice was not overwritten");
    assert_eq!(mac.run(), SyncReport::default());
}

#[test]
fn a_delete_marked_during_a_run_is_kept() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    let first = mac.meeting("a", "First", "Notes.\n");
    mac.meeting("b", "Second", "Notes.\n");
    mac.run();
    let id = mac.archive.sync_id(&first).unwrap();
    let revision = mac.archive.read(&first).unwrap().revision;
    mac.archive.write(&first, "## Decisions\n\n- Changed\n", &revision).unwrap();

    let owner = Sync::new(mac.state_path.clone(), mac.archive.clone());
    let folder = first.clone();
    server.model().during_first_push = Some(Box::new(move || owner.mark_deleted(&folder).unwrap()));
    mac.run();

    assert_eq!(mac.state().pending_deletes, vec![id.clone()]);
    std::fs::remove_dir_all(mac.archive.resolve(&first).unwrap()).unwrap();
    assert_eq!(mac.run().deleted, 1);
    assert!(server.model().meetings[&id].deleted);
}

#[test]
fn a_busy_server_stops_the_run_and_counts_a_failure() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    for id in ["a", "b", "c"] {
        mac.meeting(id, &format!("Meeting {id}"), "Notes.\n");
    }
    server.model().busy_after = Some(5);

    let report = mac.run();

    assert_eq!((report.pushed, report.failed), (5, 1));
    assert_eq!(server.model().puts, 6, "it stopped asking once the server said it was busy");
    assert!(mac.state().last_synced_at.is_none());

    server.model().busy_after = None;
    assert_eq!(mac.run(), SyncReport { pushed: 7, deleted: 0, failed: 0 });
}

#[test]
fn an_oversized_part_does_not_block_the_others() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    mac.meeting("a", "Weekly sync", "Notes.\n");
    server.model().too_large = Some("transcript");

    let report = mac.run();

    assert_eq!((report.pushed, report.failed), (3, 1));
    let id = only_id(&mac);
    assert!(server.model().meetings[&id].parts.contains_key("my-notes"));
    assert!(mac.sync.status().paused.is_none());
}

#[test]
fn a_folder_with_no_notes_file_is_left_alone() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    mac.meeting("a", "Weekly sync", "Notes.\n");
    let bare = mac.archive.root().join("Hand-made folder");
    std::fs::create_dir(&bare).unwrap();
    std::fs::write(bare.join("Transcript.md"), "**Priya Shah** 0:01\nHello\n").unwrap();

    assert_eq!(mac.run().pushed, 4);

    assert!(!bare.join(NOTES).exists(), "sync did not create a notes file");
    assert_eq!(server.model().meetings.len(), 1);
}

#[test]
fn deleting_a_meeting_the_server_never_had_is_not_an_error() {
    let server = Server::start();
    let mac = Mac::syncing(&server);

    assert!(mac.sync.remove_from_web(TOKEN, "5f0c1c5e-2f0b-4d5e-9b1a-00000000ffff").is_ok());
}

#[test]
fn the_mac_learns_which_ai_apps_can_read_the_notes() {
    let server = Server::start();
    let mac = Mac::syncing(&server);
    mac.meeting("a", "Weekly sync", "Notes.\n");
    mac.run();
    assert!(mac.sync.status().ai_apps.is_empty());

    server.model().ai_apps = vec!["Claude"];
    mac.run();

    assert_eq!(mac.sync.status().ai_apps, vec!["Claude".to_owned()]);
}
