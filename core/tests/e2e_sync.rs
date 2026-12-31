//! Syncs a real notes folder to a real, running copy of the web app.
//!
//! Run it through `scripts/e2e-sync.sh`, which starts the server, runs this, and then
//! opens what arrived with the browser's build of the encryption.

use sift_core::archive::{Archive, NewMeeting};
use sift_core::sync::{Sync, SyncReport};
use std::path::{Path, PathBuf};
use std::process::Command;

const EMAIL: &str = "priya@example.com";
const PASSPHRASE: &str = "correct horse battery staple";

fn artisan(web: &Path, args: &[&str]) -> String {
    let output = Command::new("php").arg("artisan").args(args).current_dir(web).output().unwrap();
    assert!(
        output.status.success(),
        "artisan {args:?} failed: {}",
        String::from_utf8_lossy(&output.stderr)
    );
    String::from_utf8(output.stdout).unwrap().trim().lines().last().unwrap_or_default().to_owned()
}

fn meeting(archive: &Archive, id: &str, title: &str, notes: &str, transcript: &str) -> String {
    archive
        .create(&NewMeeting {
            id,
            title,
            started_at: "2026-12-22T14:00:00Z".parse().unwrap(),
            ended_at: Some("2026-12-22T14:32:00Z".parse().unwrap()),
            app: Some("Zoom"),
            attendees: &["Priya Shah <priya@example.com>".into(), "Marcus Lane".into()],
            location: None,
            event_link: None,
            tags: &["northwind".into()],
            notes,
            transcript,
            jottings: "",
        })
        .unwrap()
}

#[test]
#[ignore = "needs a running web app; use scripts/e2e-sync.sh"]
fn a_mac_signs_in_and_syncs_to_the_web_app() {
    let server = std::env::var("SIFT_E2E_SERVER").expect("SIFT_E2E_SERVER");
    let web = PathBuf::from(std::env::var("SIFT_E2E_WEB").expect("SIFT_E2E_WEB"));
    let out = PathBuf::from(std::env::var("SIFT_E2E_OUT").expect("SIFT_E2E_OUT"));

    let dir = tempfile::tempdir().unwrap();
    let archive = Archive::new(&dir.path().join("notes"));
    let sync = Sync::new(dir.path().join("data/sync.json"), archive.clone());

    // Sign in the way the app does, with the approval page stood in for by a command.
    sync.set_server(&server).unwrap();
    let request = sync.begin_connect("End-to-end Mac");
    let challenge = request.url.rsplit("challenge=").next().unwrap();
    let code = artisan(&web, &["sift:approve-device", EMAIL, "End-to-end Mac", challenge]);
    assert!(
        sync.finish_connect(&code, "the-wrong-verifier-the-wrong-verifier-0123456789").is_err()
    );
    let token = sync.finish_connect(&code, &request.verifier).unwrap();
    assert!(sync.finish_connect(&code, &request.verifier).is_err(), "a code works once");

    assert!(!sync.has_key(&token).unwrap());
    let key = sync.create_key(&token, PASSPHRASE).unwrap();
    assert_eq!(sync.unlock(&token, PASSPHRASE).unwrap(), key);
    assert!(sync.unlock(&token, "not the passphrase at all").is_err());

    let launch_notes = "The launch moves to Friday.\n\n## Your action items\n\n- [ ] Send the budget\n\n## Decisions\n\n- Launch on Friday\n";
    let launch = meeting(
        &archive,
        "a",
        "Northwind website launch",
        launch_notes,
        "**Priya Shah** 0:08\nAre we still on for Friday?\n",
    );
    let standup = meeting(
        &archive,
        "b",
        "Daily standup",
        "Search is ready to try.\n",
        "**Marcus Lane** 0:15\nImports are passing now.\n",
    );
    let scrapped = meeting(
        &archive,
        "c",
        "Scrapped idea",
        "Never mind.\n",
        "**Marcus Lane** 0:01\nNever mind.\n",
    );

    assert_eq!(sync.run(&token, &key).unwrap(), SyncReport { pushed: 9, deleted: 0, failed: 0 });
    assert_eq!(
        sync.run(&token, &key).unwrap(),
        SyncReport::default(),
        "a second run has nothing to do"
    );

    // Edit one meeting, and delete another the way Sift does.
    let edited = "Search is ready, and it stays internal until Monday.\n";
    let revision = archive.read(&standup).unwrap().revision;
    archive.write(&standup, edited, &revision).unwrap();
    let scrapped_id = archive.sync_id(&scrapped).unwrap();
    sync.mark_deleted(&scrapped).unwrap();
    std::fs::remove_dir_all(archive.resolve(&scrapped).unwrap()).unwrap();

    let second = sync.run(&token, &key).unwrap();
    assert_eq!((second.deleted, second.failed), (1, 0));
    assert_eq!(second.pushed, 2, "the edited notes and their summary");

    let status = sync.status();
    assert!(status.paused.is_none() && status.missing.is_empty() && status.refused.is_empty());
    assert_eq!(status.email.as_deref(), Some(EMAIL));

    let expected = serde_json::json!({
        "email": EMAIL,
        "passphrase": PASSPHRASE,
        "meetings": [
            {
                "id": archive.sync_id(&launch).unwrap(),
                "title": "Northwind website launch",
                "duration_minutes": 32,
                "tags": ["northwind"],
                "attendees": ["Priya Shah", "Marcus Lane"],
                "has_open_items": true,
                "notes": launch_notes,
                "transcript": "**Priya Shah** 0:08\nAre we still on for Friday?\n",
            },
            {
                "id": archive.sync_id(&standup).unwrap(),
                "title": "Daily standup",
                "duration_minutes": 32,
                "tags": ["northwind"],
                "attendees": ["Priya Shah", "Marcus Lane"],
                "has_open_items": false,
                "notes": edited,
                "transcript": "**Marcus Lane** 0:15\nImports are passing now.\n",
            },
        ],
        "deleted": [scrapped_id],
    });
    std::fs::write(out, serde_json::to_string_pretty(&expected).unwrap()).unwrap();
}
