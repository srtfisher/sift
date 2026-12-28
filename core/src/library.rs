//! Working state for each recording: its stage, audio and transcript, in Application Support.

use crate::error::{PathContext, Result, SiftError, write_atomically};
use crate::voices::Presence;
use jiff::{SignedDuration, Timestamp};
use serde::{Deserialize, Serialize};
use std::path::{Component, Path, PathBuf};

const AUDIO: [&str; 2] = ["mic.caf", "call.caf"];
/// How long after a crash a call is likely to still be going on.
const RESUMABLE: SignedDuration = SignedDuration::from_mins(15);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
#[serde(rename_all = "lowercase")]
pub enum Stage {
    Recording,
    Recorded,
    Empty,
    Transcribed,
    Noted,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Meeting {
    pub id: String,
    pub app: Option<String>,
    pub stage: Stage,
    pub started_at: Timestamp,
    pub ended_at: Option<Timestamp>,
    #[serde(default)]
    pub transcribed_at: Option<Timestamp>,
    pub on_speakers: bool,
    pub title: Option<String>,
    #[serde(default)]
    pub attendees: Vec<String>,
    #[serde(default)]
    pub location: Option<String>,
    #[serde(default)]
    pub event_link: Option<String>,
    /// The meeting's folder name inside the notes folder, once its notes are written.
    pub folder: Option<String>,
}

pub struct Library {
    root: PathBuf,
}

impl Library {
    pub fn open(data_dir: &Path) -> Result<Self> {
        let root = data_dir.join("meetings");
        std::fs::create_dir_all(&root).at("create", &root)?;
        Ok(Self { root })
    }

    pub fn begin(&self, app: Option<String>, now: Timestamp) -> Result<Meeting> {
        let base = now.strftime("%Y%m%dT%H%M%S").to_string();
        for n in 1.. {
            let id = if n == 1 { base.clone() } else { format!("{base}-{n}") };
            let dir = self.root.join(&id);
            match std::fs::create_dir(&dir) {
                Ok(()) => {
                    let meeting = Meeting {
                        id,
                        app,
                        stage: Stage::Recording,
                        started_at: now,
                        ended_at: None,
                        transcribed_at: None,
                        on_speakers: false,
                        title: None,
                        attendees: Vec::new(),
                        location: None,
                        event_link: None,
                        folder: None,
                    };
                    self.save(&meeting)?;
                    return Ok(meeting);
                }
                Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {}
                Err(e) => return Err(e).at("create", &dir),
            }
        }
        unreachable!()
    }

    pub fn dir(&self, id: &str) -> Result<PathBuf> {
        single_component(id).map(|id| self.root.join(id))
    }

    pub fn load(&self, id: &str) -> Result<Meeting> {
        let path = self.dir(id)?.join("meeting.json");
        let text = std::fs::read_to_string(&path).at("read", &path)?;
        serde_json::from_str(&text)
            .map_err(|e| SiftError::Files(format!("{} is damaged: {e}", path.display())))
    }

    pub fn save(&self, meeting: &Meeting) -> Result<()> {
        let json = serde_json::to_string_pretty(meeting).expect("a meeting is always valid JSON");
        write_atomically(&self.dir(&meeting.id)?.join("meeting.json"), &json)
    }

    pub fn finish(&self, id: &str, on_speakers: bool, now: Timestamp) -> Result<Meeting> {
        let mut meeting = self.load(id)?;
        meeting.stage = Stage::Recorded;
        meeting.ended_at = Some(now);
        meeting.on_speakers = on_speakers;
        self.save(&meeting)?;
        Ok(meeting)
    }

    pub fn discard(&self, id: &str) -> Result<()> {
        if self.load(id)?.stage == Stage::Noted {
            return Err(SiftError::Meeting("This meeting already has notes.".into()));
        }
        let dir = self.dir(id)?;
        std::fs::remove_dir_all(&dir).at("delete", &dir)
    }

    pub fn save_transcript(&self, id: &str, transcript: &str, now: Timestamp) -> Result<Meeting> {
        let mut meeting = self.load(id)?;
        if matches!(meeting.stage, Stage::Noted) {
            return Ok(meeting);
        }
        write_atomically(&self.dir(id)?.join("transcript.md"), transcript)?;
        let has_text = !transcript.trim().is_empty() || !self.jottings(id)?.trim().is_empty();
        meeting.stage = if has_text { Stage::Transcribed } else { Stage::Empty };
        meeting.transcribed_at = Some(now);
        self.save(&meeting)?;
        Ok(meeting)
    }

    pub fn transcript(&self, id: &str) -> Result<String> {
        let path = self.dir(id)?.join("transcript.md");
        std::fs::read_to_string(&path).at("read", &path)
    }

    /// What the owner typed during the call.
    pub fn jottings(&self, id: &str) -> Result<String> {
        let path = self.dir(id)?.join("jottings.md");
        match std::fs::read_to_string(&path) {
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(String::new()),
            text => text.at("read", &path),
        }
    }

    pub fn save_jottings(&self, id: &str, text: &str) -> Result<()> {
        write_atomically(&self.dir(id)?.join("jottings.md"), text)
    }

    pub fn presence(&self, id: &str) -> Result<Vec<Presence>> {
        let path = self.dir(id)?.join("presence.json");
        match std::fs::read(&path) {
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Vec::new()),
            // Names are a welcome extra, so a damaged file must not hold up the transcript.
            json => Ok(serde_json::from_slice(&json.at("read", &path)?).unwrap_or_default()),
        }
    }

    pub fn save_presence(&self, id: &str, presence: &[Presence]) -> Result<()> {
        let json = serde_json::to_string(presence).expect("presence is always valid JSON");
        write_atomically(&self.dir(id)?.join("presence.json"), &json)
    }

    /// Everyone the call app showed by name.
    pub fn seen(&self, id: &str) -> Vec<String> {
        let json = self.dir(id).ok().and_then(|dir| std::fs::read(dir.join("seen.json")).ok());
        json.and_then(|json| serde_json::from_slice(&json).ok()).unwrap_or_default()
    }

    pub fn save_seen(&self, id: &str, names: &[String]) -> Result<()> {
        let json = serde_json::to_string(names).expect("names are always valid JSON");
        write_atomically(&self.dir(id)?.join("seen.json"), &json)
    }

    /// Oldest first. Folders that cannot be read are skipped.
    pub fn list(&self) -> Result<Vec<Meeting>> {
        let mut meetings: Vec<Meeting> = std::fs::read_dir(&self.root)
            .at("read", &self.root)?
            .flatten()
            .filter_map(|entry| self.load(entry.file_name().to_str()?).ok())
            .collect();
        meetings.sort_by_key(|m| m.started_at);
        Ok(meetings)
    }

    /// Closes recordings that a crash or restart cut short. The latest is left open and returned if
    /// its call could still be going on. Call only at launch.
    pub fn recover(&self, now: Timestamp) -> Result<Option<Meeting>> {
        let mut open: Vec<Meeting> =
            self.list()?.into_iter().filter(|m| m.stage == Stage::Recording).collect();
        let latest = open.pop_if(|m| {
            self.last_written(&m.id).is_some_and(|t| now.duration_since(t) < RESUMABLE)
        });
        for meeting in open {
            self.close(&meeting.id)?;
        }
        Ok(latest)
    }

    /// Ends a recording that was cut short, at the last moment it has.
    pub fn close(&self, id: &str) -> Result<()> {
        let mut meeting = self.load(id)?;
        let last_written = self.last_written(id);
        meeting.stage = if last_written.is_some() { Stage::Recorded } else { Stage::Empty };
        meeting.ended_at = last_written.or(Some(meeting.started_at));
        // Unknown after a crash; assuming speakers keeps the echo checks on.
        meeting.on_speakers = true;
        self.save(&meeting)
    }

    fn last_written(&self, id: &str) -> Option<Timestamp> {
        let dir = self.dir(id).ok()?;
        AUDIO
            .iter()
            .filter_map(|name| std::fs::metadata(dir.join(name)).ok()?.modified().ok())
            .max()
            .and_then(|t| Timestamp::try_from(t).ok())
    }

    pub fn purge_audio(&self, days: u32, now: Timestamp) -> Result<()> {
        let age = SignedDuration::from_hours(24 * i64::from(days));
        for meeting in self.list()? {
            let done = matches!(meeting.stage, Stage::Empty | Stage::Transcribed | Stage::Noted);
            let ended = meeting.transcribed_at.or(meeting.ended_at).unwrap_or(meeting.started_at);
            if !done || now.duration_since(ended) < age {
                continue;
            }
            // Finished meetings live entirely in the notes folder, so nothing here is needed.
            if meeting.stage == Stage::Noted {
                let dir = self.dir(&meeting.id)?;
                std::fs::remove_dir_all(&dir).at("delete", &dir)?;
                continue;
            }
            for name in AUDIO {
                let path = self.dir(&meeting.id)?.join(name);
                if path.exists() {
                    std::fs::remove_file(&path).at("delete", &path)?;
                }
            }
        }
        Ok(())
    }
}

pub fn single_component(name: &str) -> Result<&str> {
    let mut parts = Path::new(name).components();
    match (parts.next(), parts.next()) {
        (Some(Component::Normal(only)), None) if only == name && !name.starts_with('.') => Ok(name),
        _ => Err(SiftError::Meeting(format!("\"{name}\" is not a meeting."))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn library() -> (tempfile::TempDir, Library) {
        let dir = tempfile::tempdir().unwrap();
        let library = Library::open(dir.path()).unwrap();
        (dir, library)
    }

    fn at(text: &str) -> Timestamp {
        text.parse().unwrap()
    }

    fn start() -> Timestamp {
        at("2026-12-22T14:00:00Z")
    }

    fn add_audio(library: &Library, id: &str) {
        std::fs::write(library.dir(id).unwrap().join("mic.caf"), "audio").unwrap();
    }

    #[test]
    fn meetings_starting_together_are_kept_apart() {
        let (_dir, library) = library();
        let a = library.begin(Some("Zoom".into()), start()).unwrap();
        let b = library.begin(None, start()).unwrap();
        assert_ne!(a.id, b.id);
        assert_eq!(library.list().unwrap().len(), 2);
    }

    #[test]
    fn an_interrupted_recording_is_recovered() {
        let (_dir, library) = library();
        let kept = library.begin(None, start()).unwrap().id;
        add_audio(&library, &kept);
        let silent = library.begin(None, start()).unwrap().id;
        let later = Timestamp::now() + SignedDuration::from_mins(16);
        assert!(library.recover(later).unwrap().is_none());
        assert_eq!(library.load(&kept).unwrap().stage, Stage::Recorded);
        assert!(library.load(&kept).unwrap().ended_at.is_some());
        assert_eq!(library.load(&silent).unwrap().stage, Stage::Empty);
    }

    #[test]
    fn only_the_latest_recording_can_be_carried_on() {
        let (_dir, library) = library();
        let older = library.begin(None, start()).unwrap().id;
        let latest = library.begin(Some("Zoom".into()), at("2026-12-22T15:00:00Z")).unwrap().id;
        add_audio(&library, &older);
        add_audio(&library, &latest);
        let open = library.recover(Timestamp::now()).unwrap().unwrap();
        assert_eq!((&open.id, open.stage), (&latest, Stage::Recording));
        assert_eq!(library.load(&older).unwrap().stage, Stage::Recorded);

        library.close(&latest).unwrap();
        let closed = library.load(&latest).unwrap();
        assert_eq!((closed.stage, closed.on_speakers), (Stage::Recorded, true));
        assert!(library.recover(Timestamp::now()).unwrap().is_none());
    }

    #[test]
    fn an_empty_transcript_ends_the_meeting() {
        let (_dir, library) = library();
        let id = library.begin(None, start()).unwrap().id;
        assert_eq!(library.save_transcript(&id, " \n", start()).unwrap().stage, Stage::Empty);
        assert_eq!(library.save_transcript(&id, "hi", start()).unwrap().stage, Stage::Transcribed);
        assert_eq!(library.transcript(&id).unwrap(), "hi");
    }

    #[test]
    fn typed_notes_are_kept_even_when_nobody_spoke() {
        let (_dir, library) = library();
        let id = library.begin(None, start()).unwrap().id;
        assert_eq!(library.jottings(&id).unwrap(), "");
        library.save_jottings(&id, "call the bank").unwrap();
        assert_eq!(library.save_transcript(&id, "", start()).unwrap().stage, Stage::Transcribed);
        assert_eq!(library.jottings(&id).unwrap(), "call the bank");
    }

    #[test]
    fn audio_is_deleted_only_when_old_and_transcribed() {
        let (_dir, library) = library();
        let mut ids = Vec::new();
        for _ in 0..2 {
            let id = library.begin(None, start()).unwrap().id;
            add_audio(&library, &id);
            library.finish(&id, false, start()).unwrap();
            ids.push(id);
        }
        library.save_transcript(&ids[0], "hi", at("2026-12-24T14:00:00Z")).unwrap();
        let has_audio = |id: &str| library.dir(id).unwrap().join("mic.caf").exists();

        library.purge_audio(7, at("2026-12-31T13:59:59Z")).unwrap();
        assert!(has_audio(&ids[0]));
        library.purge_audio(7, at("2026-12-31T14:00:00Z")).unwrap();
        assert!(!has_audio(&ids[0]) && has_audio(&ids[1]));
        assert_eq!(library.transcript(&ids[0]).unwrap(), "hi");
    }

    #[test]
    fn finished_meetings_are_cleared_once_old() {
        let (_dir, library) = library();
        let mut meeting = library.begin(None, start()).unwrap();
        meeting.stage = Stage::Noted;
        library.save(&meeting).unwrap();
        library.purge_audio(7, at("2026-12-28T14:00:00Z")).unwrap();
        assert_eq!(library.list().unwrap().len(), 1);
        library.purge_audio(7, at("2026-12-30T14:00:00Z")).unwrap();
        assert!(library.list().unwrap().is_empty());
    }

    #[test]
    fn a_damaged_meeting_does_not_hide_the_others() {
        let (_dir, library) = library();
        let bad = library.begin(None, start()).unwrap().id;
        std::fs::write(library.dir(&bad).unwrap().join("meeting.json"), "{").unwrap();
        library.begin(None, start()).unwrap();
        assert_eq!(library.list().unwrap().len(), 1);
    }

    #[test]
    fn ids_cannot_reach_outside_the_library() {
        let (_dir, library) = library();
        for id in ["", ".", "..", "../x", "/etc", "a/b", "a/", ".hidden"] {
            assert!(library.dir(id).is_err(), "{id}");
        }
    }

    #[test]
    fn discarding_removes_a_recording_but_never_finished_notes() {
        let (_dir, library) = library();
        let mut meeting = library.begin(None, start()).unwrap();
        meeting.stage = Stage::Noted;
        library.save(&meeting).unwrap();
        assert!(library.discard(&meeting.id).is_err());
        meeting.stage = Stage::Recording;
        library.save(&meeting).unwrap();
        library.discard(&meeting.id).unwrap();
        assert!(library.list().unwrap().is_empty());
    }
}
