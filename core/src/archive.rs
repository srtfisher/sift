//! Past meetings, read straight from the Markdown files in the notes folder.

use crate::error::{Held, PathContext, Result, SiftError, write_atomically};
use crate::library::single_component;
use crate::names::{self, Book, Names};
use crate::people::Person;
use crate::tags;
use crate::transcript;
use jiff::{Timestamp, ZonedDateTime, tz::TimeZone};
use serde::Deserialize;
use std::collections::{BTreeMap, HashMap};
use std::fs::DirEntry;
use std::hash::{DefaultHasher, Hash, Hasher};
use std::os::unix::fs::{DirBuilderExt, MetadataExt};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

pub const NOTES: &str = "Notes.md";
pub const TRANSCRIPT: &str = "Transcript.md";
/// What the owner typed during the call, as they typed it.
pub const JOTTINGS: &str = "My Notes.md";

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct ArchivedMeeting {
    pub folder: String,
    pub id: Option<String>,
    pub title: String,
    /// Milliseconds since 1970.
    pub started_at: Option<i64>,
    pub app: Option<String>,
    /// In the stored form, which may include email addresses, with the names Sift knows.
    pub attendees: Vec<String>,
    pub people: Vec<Person>,
    pub location: Option<String>,
    pub event_link: Option<String>,
    pub tags: Vec<String>,
    /// Whether the owner has action items left to check off.
    pub has_open_items: bool,
    pub snippet: Option<String>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct Listing {
    /// Newest first.
    pub meetings: Vec<ArchivedMeeting>,
    /// Every tag in use, most used first, whatever was searched for.
    pub tags: Vec<String>,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct MeetingText {
    pub notes: String,
    /// Identifies the notes as they were on disk. Pass it back when saving.
    pub revision: String,
    pub transcript: Option<String>,
    pub jottings: Option<String>,
    /// How long the call was. For meetings that don't say, when someone last spoke.
    pub minutes: Option<u32>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum Saved {
    Written { revision: String },
    KeptCopy { file: String },
}

#[derive(Default, Deserialize)]
#[serde(default)]
struct Header {
    id: Option<serde_yaml_ng::Value>,
    title: Option<serde_yaml_ng::Value>,
    date: Option<serde_yaml_ng::Value>,
    minutes: Option<serde_yaml_ng::Value>,
    app: Option<serde_yaml_ng::Value>,
    attendees: Option<serde_yaml_ng::Value>,
    location: Option<serde_yaml_ng::Value>,
    event: Option<serde_yaml_ng::Value>,
    tags: Option<serde_yaml_ng::Value>,
    sync_id: Option<serde_yaml_ng::Value>,
}

pub struct NewMeeting<'a> {
    pub id: &'a str,
    pub title: &'a str,
    pub started_at: Timestamp,
    pub ended_at: Option<Timestamp>,
    pub app: Option<&'a str>,
    pub attendees: &'a [String],
    pub location: Option<&'a str>,
    pub event_link: Option<&'a str>,
    pub tags: &'a [String],
    pub notes: &'a str,
    pub transcript: &'a str,
    pub jottings: &'a str,
}

/// Changes whenever a file does, even when the new contents are just as long.
#[derive(Clone, Copy, PartialEq)]
struct Stamp {
    inode: u64,
    size: u64,
    modified: (i64, i64),
    changed: (i64, i64),
}

type Known = HashMap<String, (Stamp, ArchivedMeeting)>;

#[derive(Clone)]
pub struct Archive {
    root: PathBuf,
    names: Option<Names>,
    /// What the last listing read, so the next one only reads notes that changed.
    known: Arc<Mutex<Arc<Known>>>,
    /// Held while notes are read, changed and written back, so a save and a sync never
    /// overwrite each other's change to the same file.
    writing: Arc<Mutex<()>>,
}

impl Archive {
    pub fn new(root: &Path) -> Self {
        Self { root: root.to_owned(), names: None, known: Arc::default(), writing: Arc::default() }
    }

    /// Shows people by the names kept here.
    pub fn with_names(self, names: Names) -> Self {
        Self { names: Some(names), ..self }
    }

    fn book(&self) -> Book {
        self.names.as_ref().map(Names::book).unwrap_or_default()
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    pub fn create(&self, meeting: &NewMeeting) -> Result<String> {
        create_private_dir(&self.root)?;
        let start = meeting.started_at.to_zoned_datetime(TimeZone::system());
        let base = format!("{} {}", start.strftime("%Y-%m-%d %H%M"), file_name(meeting.title));
        let header = header(meeting, &start);

        // Built under a hidden name first, so a crash never leaves a meeting with half its files.
        let staging = self.root.join(format!(".{}", meeting.id));
        create_private_dir(&staging)?;
        write_atomically(&staging.join(NOTES), &format!("{header}{}", meeting.notes))?;
        write_atomically(&staging.join(TRANSCRIPT), &format!("{header}{}", meeting.transcript))?;
        if !meeting.jottings.trim().is_empty() {
            write_atomically(&staging.join(JOTTINGS), &format!("{header}{}", meeting.jottings))?;
        }

        let folder = (1..)
            .map(|n| if n == 1 { base.clone() } else { format!("{base} {n}") })
            .find(|name| !self.root.join(name).exists())
            .expect("some number is free");
        let path = self.root.join(&folder);
        std::fs::rename(&staging, &path).at("create", &path)?;
        Ok(folder)
    }

    pub fn find(&self, id: &str) -> Result<Option<String>> {
        Ok(self.list()?.into_iter().find(|m| m.id.as_deref() == Some(id)).map(|m| m.folder))
    }

    pub fn id(&self, folder: &str) -> Option<String> {
        self.meeting(folder)?.id
    }

    pub fn meeting(&self, folder: &str) -> Option<ArchivedMeeting> {
        let dir = self.resolve(folder).ok()?;
        let meeting = summarize(folder, &dir, read_lossy(&dir.join(NOTES)).as_deref())?;
        Some(named(&meeting, &self.book()))
    }

    pub fn list(&self) -> Result<Vec<ArchivedMeeting>> {
        self.search("")
    }

    /// Newest first. Matches meetings that contain every word of the query, and have every `#tag` and `@person`.
    pub fn search(&self, query: &str) -> Result<Vec<ArchivedMeeting>> {
        Ok(self.browse(query)?.meetings)
    }

    /// What `search` finds, along with every tag, from reading the folder once.
    pub fn browse(&self, query: &str) -> Result<Listing> {
        let entries: Vec<DirEntry> = match std::fs::read_dir(&self.root) {
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Vec::new(),
            entries => entries.at("read", &self.root)?.flatten().collect(),
        };
        let (wanted, terms): (Vec<String>, Vec<String>) = query
            .split_whitespace()
            .map(str::to_lowercase)
            .filter(|word| word != "#" && word != "@")
            .partition(|word| word.starts_with('#'));
        let (who, terms): (Vec<String>, Vec<String>) =
            terms.into_iter().partition(|word| word.starts_with('@'));
        let who: Vec<&str> = who.iter().map(|word| &word[1..]).collect();
        let wanted = tags::normalize_all(wanted.iter().map(String::as_str));

        let known = self.known.lock().held().clone();
        let book = self.book();
        let threads = std::thread::available_parallelism().map_or(1, |n| n.get());
        let chunk = entries.len().div_ceil(threads).max(16);
        let looked: Vec<Looked> = std::thread::scope(|scope| {
            let workers: Vec<_> = entries
                .chunks(chunk)
                .map(|entries| {
                    let look = |entry| self.look(entry, &known, &book, &wanted, &who, &terms);
                    scope.spawn(move || entries.iter().filter_map(look).collect::<Vec<_>>())
                })
                .collect();
            workers.into_iter().flat_map(|worker| worker.join().unwrap()).collect()
        });

        let mut counts: BTreeMap<&str, usize> = BTreeMap::new();
        for tag in looked.iter().flat_map(|l| &l.meeting.tags) {
            *counts.entry(tag).or_default() += 1;
        }
        let mut tags: Vec<(&str, usize)> = counts.into_iter().collect();
        tags.sort_by_key(|(_, count)| std::cmp::Reverse(*count));
        let tags = tags.into_iter().map(|(tag, _)| tag.to_owned()).collect();

        let mut meetings: Vec<ArchivedMeeting> =
            looked.iter().filter_map(|l| l.found.clone()).collect();
        meetings
            .sort_by(|a, b| b.started_at.cmp(&a.started_at).then_with(|| b.folder.cmp(&a.folder)));
        let known = looked
            .into_iter()
            .filter_map(|l| Some((l.meeting.folder.clone(), (l.stamp?, l.meeting))))
            .collect();
        *self.known.lock().held() = Arc::new(known);
        Ok(Listing { meetings, tags })
    }

    fn look(
        &self,
        entry: &DirEntry,
        known: &Known,
        book: &Book,
        wanted: &[String],
        who: &[&str],
        terms: &[String],
    ) -> Option<Looked> {
        let name = entry.file_name();
        let folder = single_component(name.to_str()?).ok()?;
        let kind = entry.file_type().ok()?;
        let dir = if kind.is_symlink() {
            self.resolve(folder).ok()?
        } else if kind.is_dir() {
            entry.path()
        } else {
            return None;
        };
        // Taken before reading, so a change made meanwhile is noticed next time.
        let stamp = stamp(&dir.join(NOTES));
        let known = known.get(folder).filter(|(old, _)| Some(*old) == stamp);
        let notes =
            (known.is_none() || !terms.is_empty()).then(|| read_lossy(&dir.join(NOTES))).flatten();
        let meeting = match known {
            Some((_, meeting)) => meeting.clone(),
            None => summarize(folder, &dir, notes.as_deref())?,
        };
        let shown = named(&meeting, book);
        let is_there = |term: &&str| shown.people.iter().any(|person| person.answers_to(term));
        let found =
            if !wanted.iter().all(|tag| meeting.tags.contains(tag)) || !who.iter().all(is_there) {
                None
            } else if terms.is_empty() {
                Some(shown)
            } else {
                matching(&shown, &dir, notes.as_deref(), terms)
            };
        Some(Looked { stamp, meeting, found })
    }

    pub fn read(&self, folder: &str) -> Result<MeetingText> {
        let dir = self.resolve(folder)?;
        let raw = read_or_empty(&dir.join(NOTES))?;
        let (front, notes) = split(&raw);
        let transcript = read_lossy(&dir.join(TRANSCRIPT)).map(|t| split(&t).1.to_owned());
        let header: Header = serde_yaml_ng::from_str(yaml(front)).unwrap_or_default();
        Ok(MeetingText {
            minutes: header
                .minutes
                .and_then(text)
                .and_then(|m| m.parse().ok())
                .or_else(|| transcript::minutes(transcript.as_deref()?)),
            revision: revision(notes),
            notes: notes.to_owned(),
            transcript,
            jottings: read_lossy(&dir.join(JOTTINGS)).map(|t| split(&t).1.to_owned()),
        })
    }

    /// Saves the notes, unless they changed on disk since `based_on`; then the text goes to a copy.
    pub fn write(&self, folder: &str, text: &str, based_on: &str) -> Result<Saved> {
        let dir = self.resolve(folder)?;
        let path = dir.join(NOTES);
        let _writing = self.writing.lock().held();
        let raw = read_or_empty(&path)?;
        let (front, on_disk) = split(&raw);
        if on_disk == text {
            return Ok(Saved::Written { revision: revision(text) });
        }
        if revision(on_disk) != based_on {
            let stamp = ZonedDateTime::now().strftime("%Y-%m-%d %H%M%S%3f").to_string();
            let file = format!("Notes (Sift copy {stamp}).md");
            write_atomically(&dir.join(&file), text)?;
            return Ok(Saved::KeptCopy { file });
        }
        write_atomically(&path, &join(front, text))?;
        Ok(Saved::Written { revision: revision(text) })
    }

    pub fn set_tags(&self, folder: &str, tags: &[String]) -> Result<()> {
        let path = self.resolve(folder)?.join(NOTES);
        let _writing = self.writing.lock().held();
        let raw = read_or_empty(&path)?;
        let (front, body) = split(&raw);
        if serde_yaml_ng::from_str::<Header>(yaml(front)).is_err() {
            return Err(SiftError::Meeting(
                "The details at the top of these notes have a typo, so tags can't be saved.".into(),
            ));
        }
        let changed = tags::set(front, tags);
        if serde_yaml_ng::from_str::<Header>(yaml(&changed)).is_err() {
            return Err(SiftError::Meeting("These notes' tags can't be changed here.".into()));
        }
        write_atomically(&path, &format!("{changed}{body}"))
    }

    /// The ID a meeting is known by on the web, once it has been synced.
    pub fn sync_id(&self, folder: &str) -> Option<String> {
        let raw = read_lossy(&self.resolve(folder).ok()?.join(NOTES))?;
        let header: Header = serde_yaml_ng::from_str(yaml(split(&raw).0)).ok()?;
        header.sync_id.and_then(text).filter(|id| !id.is_empty())
    }

    pub fn has_notes(&self, folder: &str) -> bool {
        self.resolve(folder).is_ok_and(|dir| dir.join(NOTES).is_file())
    }

    pub fn set_sync_id(&self, folder: &str, id: &str) -> Result<()> {
        let path = self.resolve(folder)?.join(NOTES);
        let _writing = self.writing.lock().held();
        let raw = read_or_empty(&path)?;
        let (front, body) = split(&raw);
        let changed = crate::front::set(front, "sync_id", id);
        if serde_yaml_ng::from_str::<Header>(yaml(&changed)).is_err() {
            return Err(SiftError::Meeting(
                "The details at the top of these notes have a typo, so they can't be synced."
                    .into(),
            ));
        }
        write_atomically(&path, &format!("{changed}{body}"))
    }

    /// Every tag in use, most used first.
    pub fn tags(&self) -> Result<Vec<String>> {
        Ok(self.browse("")?.tags)
    }

    pub fn resolve(&self, folder: &str) -> Result<PathBuf> {
        let path = self.root.join(single_component(folder)?);
        let gone = || SiftError::Meeting(format!("\"{folder}\" is no longer in the notes folder."));
        let real = path.canonicalize().map_err(|_| gone())?;
        let root = self.root.canonicalize().map_err(|_| gone())?;
        if real.parent() == Some(&root) && real.is_dir() { Ok(path) } else { Err(gone()) }
    }
}

struct Looked {
    stamp: Option<Stamp>,
    /// As stored, so that a name learned later still applies.
    meeting: ArchivedMeeting,
    /// The meeting with its snippet, if it matches the search.
    found: Option<ArchivedMeeting>,
}

fn stamp(path: &Path) -> Option<Stamp> {
    let file = std::fs::metadata(path).ok()?;
    Some(Stamp {
        inode: file.ino(),
        size: file.size(),
        modified: (file.mtime(), file.mtime_nsec()),
        changed: (file.ctime(), file.ctime_nsec()),
    })
}

/// Reads a meeting's details from its notes, or from its transcript if it has no notes.
fn summarize(folder: &str, dir: &Path, notes: Option<&str>) -> Option<ArchivedMeeting> {
    let transcript = if notes.is_none() { read_lossy(&dir.join(TRANSCRIPT)) } else { None };
    let (front, body) = split(notes.or(transcript.as_deref())?);
    let header: Header = serde_yaml_ng::from_str(yaml(front)).unwrap_or_default();
    let attendees = header.attendees.map(texts).unwrap_or_default();
    Some(ArchivedMeeting {
        folder: folder.to_owned(),
        id: header.id.and_then(text),
        title: header
            .title
            .and_then(text)
            .or_else(|| heading(body))
            .unwrap_or_else(|| folder.to_owned()),
        started_at: header.date.and_then(text).and_then(|d| parse_date(&d)),
        app: header.app.and_then(text),
        people: people(&attendees),
        attendees,
        location: header.location.and_then(text),
        event_link: header.event.and_then(text).filter(|link| link.starts_with("https://")),
        tags: tags::normalize_all(
            header.tags.map(texts).unwrap_or_default().iter().map(String::as_str),
        ),
        has_open_items: notes.is_some() && has_open_items(body),
        snippet: None,
    })
}

fn people(attendees: &[String]) -> Vec<Person> {
    attendees.iter().filter_map(|a| Person::parse(a)).collect()
}

fn named(meeting: &ArchivedMeeting, book: &Book) -> ArchivedMeeting {
    let attendees = names::fill(&meeting.attendees, book);
    ArchivedMeeting { people: people(&attendees), attendees, ..meeting.clone() }
}

fn matching(
    meeting: &ArchivedMeeting,
    dir: &Path,
    notes: Option<&str>,
    terms: &[String],
) -> Option<ArchivedMeeting> {
    let transcript = read_lossy(&dir.join(TRANSCRIPT)).unwrap_or_default();
    let jottings = read_lossy(&dir.join(JOTTINGS)).unwrap_or_default();
    let (transcript, jottings) = (split(&transcript).1, split(&jottings).1);
    let body = notes.map_or(transcript, |notes| split(notes).1);
    let people = [meeting.attendees.join(" "), meeting.tags.join(" ")].join("\n");
    let all =
        [meeting.title.as_str(), &people, body, jottings, transcript].join("\n").to_lowercase();
    if !terms.iter().all(|term| all.contains(term)) {
        return None;
    }
    let snippet = snippet(body, terms)
        .or_else(|| snippet(jottings, terms))
        .or_else(|| snippet(transcript, terms));
    Some(ArchivedMeeting { snippet, ..meeting.clone() })
}

fn has_open_items(notes: &str) -> bool {
    let mut is_owners = false;
    let mut in_code = false;
    for line in notes.lines().map(str::trim) {
        if line.starts_with("```") {
            in_code = !in_code;
        } else if in_code {
            continue;
        } else if line.starts_with('#') {
            is_owners = line.trim_matches(['#', ' ']).eq_ignore_ascii_case("your action items");
        } else if is_owners && (line.starts_with("- [ ] ") || line.starts_with("* [ ] ")) {
            return true;
        }
    }
    false
}

pub fn revision(text: &str) -> String {
    let mut hasher = DefaultHasher::new();
    text.hash(&mut hasher);
    format!("{:016x}-{}", hasher.finish(), text.len())
}

/// Splits a file into its front matter, delimiters included, and everything after it, both verbatim.
fn split(raw: &str) -> (&str, &str) {
    let mut lines = raw.split_inclusive('\n');
    let is_fence = |line: &str| line.trim_end() == "---";
    let Some(first) = lines.next().filter(|line| is_fence(line)) else { return ("", raw) };
    let mut end = first.len();
    let mut closed = false;
    for line in lines {
        if closed {
            if line.trim().is_empty() {
                end += line.len();
            }
            break;
        }
        end += line.len();
        closed = is_fence(line);
    }
    if closed { raw.split_at(end) } else { ("", raw) }
}

/// The reverse of `split`, which counts one blank line after the front matter as part of it.
fn join(front: &str, body: &str) -> String {
    let newline = if front.contains("\r\n") { "\r\n" } else { "\n" };
    let mut raw = format!("{front}{body}");
    let mut separator = String::new();
    while !front.is_empty() && separator.len() < 2 * newline.len() && split(&raw).1 != body {
        separator.push_str(newline);
        raw = format!("{front}{separator}{body}");
    }
    raw
}

/// macOS lets every account on the Mac into the home folder.
fn create_private_dir(path: &Path) -> Result<()> {
    std::fs::DirBuilder::new().recursive(true).mode(0o700).create(path).at("create", path)
}

fn yaml(front: &str) -> &str {
    front.trim().trim_start_matches("---").trim_end_matches("---")
}

fn header(meeting: &NewMeeting, start: &ZonedDateTime) -> String {
    // A JSON string is also a valid quoted YAML string, whatever the title contains.
    let quote = |s: &str| serde_json::Value::from(s).to_string();
    let attendees: Vec<String> = meeting.attendees.iter().map(|a| quote(a)).collect();
    let mut out = format!(
        "---\nsift: 1\nid: {}\ntitle: {}\ndate: {}\n",
        quote(meeting.id),
        quote(meeting.title),
        start.strftime("%Y-%m-%dT%H:%M:%S%:z"),
    );
    if let Some(ended_at) = meeting.ended_at {
        let minutes = ended_at.duration_since(meeting.started_at).as_secs_f64() / 60.0;
        out.push_str(&format!("minutes: {}\n", minutes.round().max(1.0)));
    }
    if let Some(app) = meeting.app {
        out.push_str(&format!("app: {}\n", quote(app)));
    }
    if !attendees.is_empty() {
        out.push_str(&format!("attendees: [{}]\n", attendees.join(", ")));
    }
    for (key, value) in [("location", meeting.location), ("event", meeting.event_link)] {
        if let Some(value) = value {
            out.push_str(&format!("{key}: {}\n", quote(value)));
        }
    }
    tags::set(&(out + "---\n\n"), meeting.tags)
}

fn text(value: serde_yaml_ng::Value) -> Option<String> {
    let text = match value {
        serde_yaml_ng::Value::String(s) => s,
        serde_yaml_ng::Value::Number(n) => n.to_string(),
        _ => return None,
    };
    Some(text.trim().to_owned()).filter(|t| !t.is_empty())
}

fn texts(value: serde_yaml_ng::Value) -> Vec<String> {
    match value {
        serde_yaml_ng::Value::Sequence(items) => items.into_iter().filter_map(text).collect(),
        other => text(other).into_iter().collect(),
    }
}

fn parse_date(date: &str) -> Option<i64> {
    let timestamp = date.parse::<Timestamp>().ok().or_else(|| {
        let local = date.parse::<jiff::civil::DateTime>().ok()?;
        Some(local.to_zoned_datetime(TimeZone::system()).ok()?.timestamp())
    })?;
    Some(timestamp.as_millisecond())
}

fn heading(body: &str) -> Option<String> {
    let title = body.lines().find_map(|line| line.strip_prefix("# "))?.trim();
    (!title.is_empty()).then(|| title.to_owned())
}

fn snippet(body: &str, terms: &[String]) -> Option<String> {
    let line = body.lines().find(|line| {
        let line = line.to_lowercase();
        terms.iter().any(|term| line.contains(term))
    })?;
    let line = line.trim_start_matches(['#', '-', ' ', '[', ']']).replace("**", "");
    Some(line.chars().take(160).collect())
}

pub fn file_name(title: &str) -> String {
    // A name can be 255 bytes, and the date and a number to tell two meetings apart need some.
    let mut room = 200;
    let safe: String = title
        .chars()
        .map(|c| if c.is_control() || "/:\\*?\"<>|".contains(c) { ' ' } else { c })
        .take(80)
        .take_while(|c| {
            room -= c.len_utf8() as isize;
            room >= 0
        })
        .collect();
    let safe = safe.split_whitespace().collect::<Vec<_>>().join(" ");
    let safe = safe.trim_matches(['.', ' ']);
    if safe.is_empty() { "Meeting".into() } else { safe.into() }
}

fn read_lossy(path: &Path) -> Option<String> {
    std::fs::read(path).ok().map(|bytes| String::from_utf8_lossy(&bytes).into_owned())
}

fn read_or_empty(path: &Path) -> Result<String> {
    match std::fs::read_to_string(path) {
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(String::new()),
        text => text.at("read", path),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn archive() -> (tempfile::TempDir, Archive) {
        let dir = tempfile::tempdir().unwrap();
        let archive = Archive::new(&dir.path().join("Sift"));
        (dir, archive)
    }

    fn add(archive: &Archive, id: &str, title: &str, day: u32, notes: &str) -> String {
        archive
            .create(&NewMeeting {
                id,
                title,
                started_at: format!("2026-12-{day:02}T14:00:00Z").parse().unwrap(),
                ended_at: None,
                app: Some("Zoom"),
                attendees: &["Priya".into(), "O'Neil, \"Al\"".into()],
                location: Some("Room 4: \"North\""),
                event_link: Some("https://calendar.google.com/x"),
                tags: &["launch".into()],
                notes,
                transcript: "**Priya** 0:01\nThe zebra budget\n",
                jottings: "ask about walrus",
            })
            .unwrap()
    }

    fn raw(archive: &Archive, folder: &str) -> String {
        std::fs::read_to_string(archive.root.join(folder).join(NOTES)).unwrap()
    }

    fn put(archive: &Archive, folder: &str, contents: &[u8]) {
        std::fs::create_dir_all(archive.root.join(folder)).unwrap();
        std::fs::write(archive.root.join(folder).join(NOTES), contents).unwrap();
    }

    #[test]
    fn knows_how_long_calls_were() {
        let (_dir, archive) = archive();
        let folder = add(&archive, "a", "Old", 1, "x");
        assert_eq!(archive.read(&folder).unwrap().minutes, Some(1));

        let length = |ended_at: &str| {
            let folder = archive
                .create(&NewMeeting {
                    id: "b",
                    title: "New",
                    started_at: "2026-12-05T14:00:00Z".parse().unwrap(),
                    ended_at: Some(ended_at.parse().unwrap()),
                    app: None,
                    attendees: &[],
                    location: None,
                    event_link: None,
                    tags: &[],
                    notes: "y",
                    transcript: "**Priya** 0:01\nHello\n",
                    jottings: "",
                })
                .unwrap();
            archive.read(&folder).unwrap().minutes
        };
        assert_eq!(length("2026-12-05T14:31:40Z"), Some(32));
        assert_eq!(length("2026-12-05T14:00:05Z"), Some(1));

        put(&archive, "By hand", b"---\nminutes: a while\n---\n\nHi");
        assert_eq!(archive.read("By hand").unwrap().minutes, None);
    }

    #[test]
    fn open_items_are_only_the_owners() {
        let (_dir, archive) = archive();
        let is_open = |id: &str, notes: &str| {
            add(&archive, id, id, 1, notes);
            archive.list().unwrap().into_iter().find(|m| m.id.as_deref() == Some(id)).unwrap()
        };
        let yours = "Summary.\n\n## Your action items\n\n- [x] Done\n- [ ] Send it\n";
        assert!(is_open("yours", yours).has_open_items);
        let done = "## Your action items\n\n- [x] Done\n\n## Everyone else\n\n- [ ] **Al:** Ship\n";
        assert!(!is_open("done", done).has_open_items);
        assert!(!is_open("renamed", "## To do\n\n- [ ] Send it\n").has_open_items);
        let code = "## Your action items\n\n```\n- [ ] sample\n```\n";
        assert!(!is_open("code", code).has_open_items);
    }

    #[test]
    fn lists_newest_first_and_round_trips_awkward_titles() {
        let (_dir, archive) = archive();
        assert!(archive.list().unwrap().is_empty());
        let title = "Q1: \"plan\" #3 / 日本 🎉";
        add(&archive, "a", "Old", 1, "x");
        add(&archive, "b", title, 5, "y");
        let list = archive.list().unwrap();
        assert_eq!([&list[0].title, &list[1].title], [title, "Old"]);
        assert_eq!(list[0].attendees, ["Priya", "\"Al\" O'Neil"]);
        assert_eq!(list[0].id.as_deref(), Some("b"));
        assert_eq!(list[0].people.len(), 2);
        assert_eq!(list[0].location.as_deref(), Some("Room 4: \"North\""));
        assert!(list[0].event_link.is_some());
        assert_eq!(list[1].started_at, Some(1_796_133_600_000));
        assert!(list[0].folder.ends_with("Q1 plan #3 日本 🎉"));
    }

    #[test]
    fn unsafe_or_repeated_titles_get_their_own_folders() {
        let (_dir, archive) = archive();
        let names: Vec<String> = ["../../etc", "", "Sync", "Sync"]
            .iter()
            .map(|t| add(&archive, "a", t, 1, ""))
            .collect();
        assert!(names[0].ends_with(" etc") && names[1].ends_with(" Meeting"));
        assert!(names[3].ends_with("Sync 2"));
        assert_eq!(archive.list().unwrap().len(), 4);
    }

    #[test]
    fn a_long_title_in_any_script_fits_in_a_file_name() {
        let dir = tempfile::tempdir().unwrap();
        let archive = Archive::new(dir.path());
        let folder = add(&archive, "a", &"会".repeat(80), 1, "");
        assert!(folder.len() < 240);
        assert_eq!(file_name(&"a".repeat(90)).len(), 80);
    }

    #[test]
    fn a_renamed_folder_is_still_found_by_id() {
        let (_dir, archive) = archive();
        let folder = add(&archive, "a", "Sync", 1, "x");
        std::fs::rename(archive.root.join(folder), archive.root.join("Renamed")).unwrap();
        assert_eq!(archive.find("a").unwrap().as_deref(), Some("Renamed"));
        assert_eq!(archive.read("Renamed").unwrap().notes, "x");
    }

    #[test]
    fn copes_with_whatever_is_in_the_folder() {
        let (_dir, archive) = archive();
        put(&archive, "No header", b"# From heading\ntext");
        put(&archive, "Broken header", b"---\ntitle: [oops\n---\nbody");
        put(&archive, "Unclosed", b"---\ntitle: x\nbody");
        put(&archive, "Not UTF-8", b"caf\xe9");
        put(&archive, "Odd types", b"---\ntitle: 2026\nattendees:\n  - Al\n  - 7\n---\n");
        std::fs::create_dir(archive.root.join("Empty folder")).unwrap();
        std::fs::write(archive.root.join("loose.txt"), "hi").unwrap();
        let list = archive.list().unwrap();
        let mut titles: Vec<&str> = list.iter().map(|m| m.title.as_str()).collect();
        titles.sort();
        assert_eq!(titles, ["2026", "Broken header", "From heading", "Not UTF-8", "Unclosed"]);
        let odd = list.iter().find(|m| m.title == "2026").unwrap();
        assert_eq!(odd.attendees, ["Al", "7"]);
    }

    #[test]
    fn a_transcript_without_notes_is_still_listed() {
        let (_dir, archive) = archive();
        let folder = add(&archive, "a", "Sync", 1, "x");
        std::fs::remove_file(archive.root.join(&folder).join(NOTES)).unwrap();
        assert_eq!(archive.list().unwrap()[0].title, "Sync");
        assert_eq!(archive.read(&folder).unwrap().notes, "");
    }

    #[test]
    fn search_covers_notes_transcripts_and_people() {
        let (_dir, archive) = archive();
        add(&archive, "a", "Sync", 1, "## Decisions\n\n- **Ship** on Friday");
        add(&archive, "b", "Other", 2, "nothing");
        let titles = |q: &str| -> Vec<String> {
            archive.search(q).unwrap().into_iter().map(|m| m.title).collect()
        };
        assert_eq!(titles("FRIDAY ship"), ["Sync"]);
        assert_eq!(titles("zebra"), ["Other", "Sync"]);
        assert_eq!(titles("priya"), ["Other", "Sync"]);
        assert_eq!(
            archive.search("walrus").unwrap()[0].snippet.as_deref(),
            Some("ask about walrus")
        );
        assert!(titles("friday giraffe").is_empty());
        assert_eq!(archive.search("friday").unwrap()[0].snippet.as_deref(), Some("Ship on Friday"));
    }

    #[test]
    fn tags_can_be_changed_searched_and_counted() {
        let (_dir, archive) = archive();
        let a = add(&archive, "a", "Sync", 1, "body\n");
        add(&archive, "b", "Other", 2, "launch party");
        let before = archive.read(&a).unwrap();
        archive.set_tags(&a, &["hiring".into(), "launch".into()]).unwrap();
        assert_eq!(archive.read(&a).unwrap().revision, before.revision);

        let titles = |q: &str| -> Vec<String> {
            archive.search(q).unwrap().into_iter().map(|m| m.title).collect()
        };
        assert_eq!(titles("#hiring"), ["Sync"]);
        assert_eq!(titles("#launch"), ["Other", "Sync"]);
        assert_eq!(titles("#launch party"), ["Other"]);
        assert!(titles("#hir").is_empty() && titles("#").len() == 2);
        assert_eq!(archive.tags().unwrap(), ["launch", "hiring"]);

        archive.set_tags(&a, &[]).unwrap();
        assert!(!raw(&archive, &a).contains("tags"));
        put(&archive, "Broken", b"---\ntitle: [oops\n---\nbody");
        assert!(archive.set_tags("Broken", &["x".into()]).is_err());
        assert_eq!(raw(&archive, "Broken"), "---\ntitle: [oops\n---\nbody");
    }

    #[test]
    fn editing_leaves_the_header_exactly_as_it_was() {
        let (_dir, archive) = archive();
        let front = "---\r\ntags: [x]\r\ntitle:   'Mine'\r\ncustom: 1 # note\r\n---\r\n\r\n";
        put(&archive, "A", format!("{front}old\r\n").as_bytes());
        let text = archive.read("A").unwrap();
        assert_eq!(text.notes, "old\r\n");
        archive.write("A", "new", &text.revision).unwrap();
        assert_eq!(raw(&archive, "A"), format!("{front}new"));
    }

    #[test]
    fn a_new_first_line_is_kept_whatever_follows_the_header() {
        let (_dir, archive) = archive();
        for header in ["---\ntitle: x\n---\n", "---\ntitle: x\n---\n\n", "---\ntitle: x\n---"] {
            put(&archive, "A", header.as_bytes());
            let mut revision = archive.read("A").unwrap().revision;
            for text in ["\nHello", "\n\nHello", "Hello"] {
                match archive.write("A", text, &revision).unwrap() {
                    Saved::Written { revision: new } => revision = new,
                    other => panic!("{header:?} {text:?} {other:?}"),
                }
                assert_eq!(archive.read("A").unwrap().notes, text, "{header:?}");
                assert_eq!(archive.list().unwrap()[0].title, "x");
            }
        }
    }

    #[test]
    fn other_accounts_cannot_read_meetings() {
        use std::os::unix::fs::PermissionsExt;
        let (_dir, archive) = archive();
        let folder = add(&archive, "a", "Sync", 1, "x");
        let mode = |path: &Path| std::fs::metadata(path).unwrap().permissions().mode() & 0o777;
        let notes = archive.root.join(&folder).join(NOTES);
        assert_eq!(mode(&archive.root), 0o700);
        assert_eq!(mode(&archive.root.join(&folder)), 0o700);

        std::fs::set_permissions(&notes, std::fs::Permissions::from_mode(0o600)).unwrap();
        let revision = archive.read(&folder).unwrap().revision;
        archive.write(&folder, "y", &revision).unwrap();
        assert_eq!(mode(&notes), 0o600);
    }

    #[test]
    fn saving_unchanged_text_does_not_touch_the_file() {
        let (_dir, archive) = archive();
        let folder = add(&archive, "a", "Sync", 1, "same");
        let modified = || {
            let path = archive.root.join(&folder).join(NOTES);
            std::fs::metadata(path).unwrap().modified().unwrap()
        };
        let before = modified();
        let revision = archive.read(&folder).unwrap().revision;
        archive.write(&folder, "same", &revision).unwrap();
        assert_eq!(before, modified());
    }

    #[test]
    fn changes_from_another_app_are_never_overwritten() {
        let (_dir, archive) = archive();
        put(&archive, "A", b"first");
        let revision = archive.read("A").unwrap().revision;
        put(&archive, "A", b"theirs");
        let mut copies = Vec::new();
        for text in ["mine 1", "mine 2"] {
            std::thread::sleep(std::time::Duration::from_millis(2));
            match archive.write("A", text, &revision).unwrap() {
                Saved::KeptCopy { file } => copies.push(file),
                other => panic!("{other:?}"),
            }
        }
        assert_eq!(raw(&archive, "A"), "theirs");
        let copy = |i: usize| std::fs::read_to_string(archive.root.join("A").join(&copies[i]));
        assert_eq!([copy(0).unwrap(), copy(1).unwrap()], ["mine 1", "mine 2"]);
    }

    #[test]
    fn cannot_reach_outside_the_notes_folder() {
        let (dir, archive) = archive();
        put(&archive, "A", b"x");
        let secret = dir.path().join("secret");
        std::fs::create_dir(&secret).unwrap();
        std::fs::write(secret.join(NOTES), "private").unwrap();
        std::os::unix::fs::symlink(&secret, archive.root.join("link")).unwrap();
        for folder in ["../secret", "link", "..", "", "gone"] {
            assert!(archive.read(folder).is_err(), "{folder}");
        }
        assert_eq!(archive.list().unwrap().len(), 1);
    }

    #[test]
    fn a_listing_notices_every_kind_of_change() {
        let (_dir, archive) = archive();
        let titles = || -> Vec<String> {
            let mut titles: Vec<String> =
                archive.list().unwrap().into_iter().map(|m| m.title).collect();
            titles.sort();
            titles
        };
        put(&archive, "A", b"# One");
        put(&archive, "B", b"# Two");
        assert_eq!(titles(), ["One", "Two"]);
        // The same length, written in place and then by replacing the file.
        put(&archive, "A", b"# Six");
        assert_eq!(titles(), ["Six", "Two"]);
        write_atomically(&archive.root.join("A").join(NOTES), "# Ten").unwrap();
        assert_eq!(titles(), ["Ten", "Two"]);
        std::fs::rename(archive.root.join("B"), archive.root.join("C")).unwrap();
        assert!(archive.list().unwrap().iter().any(|m| m.folder == "C" && m.title == "Two"));
        std::fs::remove_dir_all(archive.root.join("C")).unwrap();
        assert_eq!(titles(), ["Ten"]);
    }

    #[test]
    fn browsing_gives_every_tag_whatever_the_search() {
        let (_dir, archive) = archive();
        put(&archive, "A", b"---\ntags: [launch, budget]\n---\nzebra");
        put(&archive, "B", b"---\ntags: [launch]\n---\ngiraffe");
        for query in ["", "zebra", "#budget", "nothing"] {
            assert_eq!(archive.browse(query).unwrap().tags, ["launch", "budget"], "{query}");
        }
        assert_eq!(archive.browse("zebra").unwrap().meetings.len(), 1);
        assert_eq!(archive.browse("").unwrap().meetings[0].snippet, None);
    }

    #[test]
    fn a_thousand_meetings_search_quickly() {
        let (_dir, archive) = archive();
        let long = "word ".repeat(2_000);
        for i in 0..1_000 {
            put(
                &archive,
                &format!("Meeting {i}"),
                format!("---\ntitle: M{i}\n---\n{long}").as_bytes(),
            );
        }
        let started = std::time::Instant::now();
        assert_eq!(archive.search("word m99").unwrap().len(), 11);
        assert!(started.elapsed().as_secs() < 5, "{:?}", started.elapsed());
    }
}
