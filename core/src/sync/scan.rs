//! Reads a meeting from the notes folder in the form it is synced in.

use crate::archive::Archive;
use serde::Serialize;
use sha2::{Digest, Sha256};

/// The details the web shows in its list, sealed as the `meta` part.
#[derive(Serialize)]
struct Meta<'a> {
    title: &'a str,
    started_at: Option<i64>,
    duration_minutes: Option<u32>,
    app: Option<&'a str>,
    attendees: Vec<Attendee<'a>>,
    location: Option<&'a str>,
    tags: &'a [String],
    has_open_items: bool,
    snippet: Option<String>,
}

#[derive(Serialize)]
struct Attendee<'a> {
    name: &'a str,
    #[serde(skip_serializing_if = "Option::is_none")]
    email: Option<&'a str>,
}

pub struct Scanned {
    pub title: String,
    /// Each part's name and text. A meeting without a transcript or typed notes has no such part.
    pub parts: Vec<(&'static str, String)>,
}

pub fn scan(archive: &Archive, folder: &str) -> Option<Scanned> {
    let meeting = archive.meeting(folder)?;
    let text = archive.read(folder).ok()?;
    let meta = Meta {
        title: &meeting.title,
        started_at: meeting.started_at,
        duration_minutes: text.minutes,
        app: meeting.app.as_deref(),
        attendees: meeting
            .people
            .iter()
            .map(|person| Attendee { name: &person.name, email: person.email.as_deref() })
            .collect(),
        location: meeting.location.as_deref(),
        tags: &meeting.tags,
        has_open_items: meeting.has_open_items,
        snippet: opening(&text.notes),
    };
    let mut parts = vec![
        ("meta", serde_json::to_string(&meta).expect("meta is plain data")),
        ("notes", text.notes),
    ];
    if let Some(transcript) = text.transcript {
        parts.push(("transcript", transcript));
    }
    if let Some(jottings) = text.jottings.filter(|typed| !typed.trim().is_empty()) {
        parts.push(("my-notes", jottings));
    }
    Some(Scanned { title: meeting.title, parts })
}

pub fn hash(text: &str) -> String {
    Sha256::digest(text.as_bytes()).iter().map(|byte| format!("{byte:02x}")).collect()
}

/// The first paragraph of the notes, shortened, for the list on the web.
fn opening(notes: &str) -> Option<String> {
    let first = notes
        .lines()
        .map(str::trim)
        .skip_while(|line| line.is_empty())
        .take_while(|line| !line.is_empty() && !line.starts_with('#'))
        .collect::<Vec<_>>()
        .join(" ");
    if first.is_empty() {
        return None;
    }
    let mut short: String = first.chars().take(200).collect();
    if short.len() < first.len() {
        short.push('…');
    }
    Some(short)
}
