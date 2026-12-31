//! Everything the app calls.

use crate::archive::{Archive, ArchivedMeeting, Listing, MeetingText, NewMeeting, Saved};
use crate::ask::{self, Exchange};
use crate::assistant::{Assistant, AssistantStatus, Provider};
use crate::calendar;
use crate::claude::Claude;
use crate::claude_desktop;
use crate::codex::Codex;
use crate::config::{self, Config};
use crate::detector::{self, AudioProcess, BrowserTabs, Detector, DetectorEvent};
use crate::directory;
use crate::error::{Held, PathContext, Result, SiftError};
use crate::library::{Library, Meeting, Stage};
use crate::names::{self, Names};
use crate::notes::{self, Habits, Source};
use crate::relocate;
use crate::revise::{self, Versions};
use crate::tags;
use crate::templates::{Template, Templates};
use crate::transcript::{self, Turn, Word};
use crate::voices::{self, Clues, Presence, VoiceName};
use jiff::Timestamp;
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, RwLock};
use std::time::{Duration, Instant};

/// Each address is a search of its own, so a long list is looked up over several launches.
const MOST_LOOKUPS: usize = 30;
const ANSWER_TIMEOUT: Duration = Duration::from_secs(600);

#[derive(uniffi::Object)]
pub struct Engine {
    config: RwLock<Config>,
    account_name: String,
    clock: Instant,
    detector: Mutex<Detector>,
    processing: Mutex<()>,
    /// Recordings whose calendar event has been looked for. Locked during a search, so that
    /// writing notes waits for one already under way.
    looked_up: Mutex<HashSet<String>>,
    /// Addresses already looked up since launch, whether or not they had a name.
    asked_for: Mutex<HashSet<String>>,
    /// Held while a recording's details are read, changed and saved.
    details: Mutex<()>,
    library: Library,
    names: Names,
    config_path: PathBuf,
    archive: RwLock<Archive>,
    versions: Versions,
    templates: Templates,
    claude: Claude,
    /// Kept apart so that canceling a sign-in does not stop notes being written.
    claude_setup: Claude,
    codex: Codex,
    codex_setup: Codex,
}

/// An app that can read past meetings.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum ConnectedApp {
    ClaudeCode,
    ClaudeDesktop,
    /// The ChatGPT app and Codex, which share their settings.
    ChatGpt,
}

/// What the owner can change in Settings. Kept in config.toml.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct Preferences {
    /// Empty to use the name of the Mac account.
    pub owner_name: String,
    /// Who writes the notes.
    pub provider: Provider,
    /// The Claude model.
    pub notes_model: String,
    /// Empty for OpenAI's default.
    pub openai_model: String,
    pub use_calendar: bool,
    pub audio_retention_days: u32,
    /// Empty to look in the usual places.
    pub claude_path: String,
    /// Empty to look in the usual places.
    pub codex_path: String,
}

/// A recording and how far it has come on its way to being notes.
#[derive(Debug, Clone, uniffi::Record)]
pub struct Recording {
    pub id: String,
    pub app: Option<String>,
    pub title: Option<String>,
    pub started_at: i64,
    pub stage: Stage,
    pub mic_path: String,
    pub call_path: String,
    pub folder: Option<String>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct LiveLine {
    pub speaker: String,
    pub is_owner: bool,
    pub start: f64,
    pub text: String,
}

#[uniffi::export]
impl Engine {
    #[uniffi::constructor]
    pub fn new(data_dir: String, owner_name: String) -> Result<Arc<Self>> {
        // Otherwise writing to a `claude` that has already exited would end the whole app.
        // SAFETY: ignoring a signal installs no handler.
        unsafe { libc::signal(libc::SIGPIPE, libc::SIG_IGN) };
        let data_dir = Path::new(&data_dir);
        std::fs::create_dir_all(data_dir).at("create", data_dir)?;
        let config_path = data_dir.join("config.toml");
        let config = Config::load(&config_path)?;
        Ok(Arc::new(Self {
            account_name: owner_name,
            clock: Instant::now(),
            detector: Mutex::default(),
            processing: Mutex::default(),
            looked_up: Mutex::default(),
            asked_for: Mutex::default(),
            details: Mutex::default(),
            library: Library::open(data_dir)?,
            archive: RwLock::new(Archive::new(&config.notes_dir).with_names(Names::new(data_dir))),
            names: Names::new(data_dir),
            versions: Versions::new(data_dir),
            templates: Templates::open(data_dir)?,
            claude: Claude::new(config.claude_path.clone(), data_dir, ANSWER_TIMEOUT),
            claude_setup: Claude::new(config.claude_path.clone(), data_dir, ANSWER_TIMEOUT),
            codex: Codex::new(config.codex_path.clone(), data_dir, ANSWER_TIMEOUT),
            codex_setup: Codex::new(config.codex_path.clone(), data_dir, ANSWER_TIMEOUT),
            config: RwLock::new(config),
            config_path,
        }))
    }

    pub fn notes_dir(&self) -> String {
        self.archive().root().to_string_lossy().into_owned()
    }

    /// Keeps notes in another folder from now on, bringing the existing meetings along if asked.
    pub fn change_notes_dir(&self, path: String, move_meetings: bool) -> Result<()> {
        let Ok(_not_writing) = self.processing.try_lock() else {
            return Err(SiftError::Meeting(
                "Sift is writing notes. Change the folder when it's done.".into(),
            ));
        };
        let new = Path::new(&path);
        let mut archive = self.archive.write().held();
        relocate::check(archive.root(), new)?;
        let save = || {
            let mut config = self.config.write().held();
            *config = relocate::save_setting(&self.config_path, new)?;
            Ok(())
        };
        if move_meetings {
            relocate::move_meetings(archive.root(), new, save)?;
        } else {
            save()?;
        }
        *archive = Archive::new(new).with_names(self.names.clone());
        Ok(())
    }

    pub fn preferences(&self) -> Preferences {
        let config = self.config();
        let path = |path: Option<PathBuf>| {
            path.map(|path| path.to_string_lossy().into_owned()).unwrap_or_default()
        };
        Preferences {
            owner_name: config.owner_name.unwrap_or_default(),
            provider: config.provider,
            notes_model: config.notes_model,
            openai_model: config.openai_model,
            use_calendar: config.use_calendar,
            audio_retention_days: config.audio_retention_days,
            claude_path: path(config.claude_path),
            codex_path: path(config.codex_path),
        }
    }

    /// Saves whatever differs from the current preferences, and uses it from now on.
    pub fn change_preferences(&self, new: Preferences) -> Result<()> {
        let old = self.preferences();
        let mut changes: Vec<(&str, toml_edit::Value)> = Vec::new();
        if new.owner_name != old.owner_name {
            changes.push(("owner_name", new.owner_name.into()));
        }
        if new.provider != old.provider {
            changes.push(("provider", new.provider.key().into()));
        }
        if new.openai_model != old.openai_model {
            changes.push(("openai_model", new.openai_model.into()));
        }
        if new.codex_path != old.codex_path {
            changes.push(("codex_path", new.codex_path.into()));
        }
        if new.notes_model != old.notes_model {
            changes.push(("notes_model", new.notes_model.into()));
        }
        if new.use_calendar != old.use_calendar {
            changes.push(("use_calendar", new.use_calendar.into()));
        }
        if new.audio_retention_days != old.audio_retention_days {
            changes.push(("audio_retention_days", i64::from(new.audio_retention_days).into()));
        }
        if new.claude_path != old.claude_path {
            changes.push(("claude_path", new.claude_path.into()));
        }
        if changes.is_empty() {
            return Ok(());
        }
        let mut config = self.config.write().held();
        *config = config::edit(&self.config_path, changes)?;
        self.claude.set_path(config.claude_path.clone());
        self.claude_setup.set_path(config.claude_path.clone());
        self.codex.set_path(config.codex_path.clone());
        self.codex_setup.set_path(config.codex_path.clone());
        Ok(())
    }

    /// Bundle IDs of the browsers Sift can notice calls in.
    pub fn supported_browsers(&self) -> Vec<String> {
        detector::browsers()
    }

    pub fn browsers_to_check(&self, processes: Vec<AudioProcess>) -> Vec<String> {
        self.detector.lock().held().browsers_to_check(&processes)
    }

    pub fn observe(
        &self,
        processes: Vec<AudioProcess>,
        tabs: Vec<BrowserTabs>,
    ) -> Vec<DetectorEvent> {
        let now = self.clock.elapsed().as_millis() as u64;
        self.detector.lock().held().observe(&processes, &tabs, now)
    }

    /// Closes recordings that were cut short, except one whose call could still be going on. That
    /// one must be recorded into again or closed. Call once, at launch, before recording anything.
    pub fn recover(&self) -> Result<Option<Recording>> {
        self.library.recover(Timestamp::now())?.map(|m| self.recording(m)).transpose()
    }

    /// Ends a recording that `recover` left open.
    pub fn close(&self, id: String) -> Result<()> {
        self.library.close(&id)
    }

    pub fn delete_old_audio(&self) -> Result<()> {
        self.library.purge_audio(self.config().audio_retention_days, Timestamp::now())
    }

    pub fn begin(&self, app: Option<String>) -> Result<Recording> {
        self.recording(self.library.begin(app, Timestamp::now())?)
    }

    pub fn finish(&self, id: String, on_speakers: bool) -> Result<Recording> {
        let _saving = self.details.lock().held();
        self.recording(self.library.finish(&id, on_speakers, Timestamp::now())?)
    }

    pub fn discard(&self, id: String) -> Result<()> {
        self.library.discard(&id)
    }

    /// Recordings that do not have notes yet, oldest first.
    pub fn unfinished(&self) -> Result<Vec<Recording>> {
        let meetings = self.library.list()?.into_iter();
        meetings
            .filter(|m| matches!(m.stage, Stage::Recorded | Stage::Transcribed))
            .map(|m| self.recording(m))
            .collect()
    }

    /// What the owner has typed during a call that is still being recorded.
    pub fn jottings(&self, id: String) -> Result<String> {
        self.library.jottings(&id)
    }

    pub fn save_jottings(&self, id: String, text: String) -> Result<()> {
        self.library.save_jottings(&id, &text)
    }

    /// The owner's name, from Settings or the Mac account.
    pub fn owner_name(&self) -> String {
        self.owner()
    }

    /// Keeps who was unmuted when, for the finished transcript.
    pub fn save_presence(&self, id: String, presence: Vec<Presence>) -> Result<()> {
        self.library.save_presence(&id, &presence)
    }

    pub fn presence(&self, id: String) -> Result<Vec<Presence>> {
        self.library.presence(&id)
    }

    pub fn seen(&self, id: String) -> Vec<String> {
        self.library.seen(&id)
    }

    /// Keeps everyone the call app showed by name, to match with the guests' addresses.
    pub fn save_seen(&self, id: String, names: Vec<String>) -> Result<()> {
        self.library.save_seen(&id, &names)
    }

    /// Shows whoever has this address by another name in every meeting. An empty name undoes it.
    pub fn rename_person(&self, email: String, name: String) -> Result<()> {
        let _saving = self.details.lock().held();
        self.names.set(&email, &name)
    }

    /// Names the voices on a call that is still going on, and returns every name known so far.
    /// Slow when it has to ask the assistant.
    pub fn name_voices(
        &self,
        id: String,
        mic: Vec<Word>,
        call: Vec<Word>,
        clues: Clues,
    ) -> Result<Vec<VoiceName>> {
        let owner = self.owner();
        let config = self.config();
        let model = match config.provider {
            Provider::Claude => "sonnet",
            Provider::OpenAi => &config.openai_model,
        };
        let attendees = names::fill(&self.library.load(&id)?.attendees, &self.names.book());
        let details = voices::Call { owner: &owner, attendees: &attendees };
        voices::name(self.assistant(), model, &details, &call, &clues, |labels| {
            transcript::render(&transcript::build(&owner, &mic, &call, labels, true))
        })
    }

    /// A transcript of what has been said so far.
    pub fn live_lines(&self, mic: Vec<Word>, call: Vec<Word>, clues: Clues) -> Vec<LiveLine> {
        let owner = self.owner();
        transcript::build(&owner, &mic, &call, &voices::label(&call, &clues), true)
            .into_iter()
            .map(|u| LiveLine {
                is_owner: u.speaker == owner,
                speaker: u.speaker,
                start: u.start,
                text: u.text,
            })
            .collect()
    }

    pub fn save_transcript(
        &self,
        id: String,
        mic: Vec<Word>,
        call: Vec<Word>,
        turns: Vec<Turn>,
    ) -> Result<Recording> {
        let on_speakers = self.library.load(&id)?.on_speakers;
        let clues = Clues { turns, presence: self.library.presence(&id)?, names: Vec::new() };
        let labels = voices::label(&call, &clues);
        let utterances = transcript::build(&self.owner(), &mic, &call, &labels, on_speakers);
        let _saving = self.details.lock().held();
        self.recording(self.library.save_transcript(
            &id,
            &transcript::render(&utterances),
            Timestamp::now(),
        )?)
    }

    /// Finds the calendar event a recording belongs to. `write_notes` does this too, but it takes a
    /// while and needs no transcript, so it can start sooner.
    pub fn find_event(&self, id: String) -> Result<()> {
        let mut looked_up = self.looked_up.lock().held();
        let config = self.config();
        let meeting = self.library.load(&id)?;
        // The calendar is reached through the owner's Claude account.
        if !config.use_calendar
            || config.provider != Provider::Claude
            || meeting.title.is_some()
            || looked_up.contains(&id)
        {
            return Ok(());
        }
        // A title and attendees are welcome extras, so failing to find them is not an error.
        let Ok(event) = calendar::find_event(&self.claude, meeting.started_at) else {
            return Ok(());
        };
        looked_up.insert(id.clone());
        if let Some(event) = event {
            let attendees = event.attendees();
            let saving = self.details.lock().held();
            let mut meeting = self.library.load(&id)?;
            meeting.title = Some(event.title.trim().to_owned());
            meeting.attendees = attendees.clone();
            meeting.location = event.location();
            meeting.event_link = event.link();
            self.library.save(&meeting)?;
            drop(saving);
            // Names are a welcome extra too.
            let _ = self.look_up_names(&attendees);
        }
        Ok(())
    }

    /// Looks up the names missing from past meetings, and returns whether it found any. Slow.
    pub fn find_names(&self) -> Result<bool> {
        let meetings = self.archive().list()?;
        let attendees: Vec<String> = meetings.into_iter().flat_map(|m| m.attendees).collect();
        self.look_up_names(&attendees)
    }

    /// Writes the notes for a transcribed recording. Safe to repeat after a failure.
    pub fn write_notes(&self, id: String) -> Result<Recording> {
        let _one_at_a_time = self.processing.lock().held();
        let mut meeting = self.library.load(&id)?;
        match meeting.stage {
            Stage::Transcribed => {}
            Stage::Noted | Stage::Empty => return self.recording(meeting),
            Stage::Recording | Stage::Recorded => {
                return Err(SiftError::Meeting("This recording has no transcript yet.".into()));
            }
        }
        meeting.folder = self.archive().find(&id)?;
        if meeting.folder.is_none() {
            self.find_event(id.clone())?;
            meeting = self.library.load(&id)?;
            {
                let _saving = self.details.lock().held();
                // Names are a welcome extra, so failing to keep them must not hold up the notes.
                let _ = self.names.learn(&meeting.attendees, &self.library.seen(&id));
            }
            let attendees = names::fill(&meeting.attendees, &self.names.book());
            let transcript = self.library.transcript(&id)?;
            let jottings = self.library.jottings(&id)?;
            let notes = notes::write(
                self.assistant(),
                &self.model(),
                &self.owner(),
                &Source {
                    title: meeting.title.as_deref(),
                    started_at: Some(meeting.started_at),
                    attendees: &attendees,
                    transcript: &transcript,
                    jottings: &jottings,
                },
                &self.habits(None)?,
            )?;
            let title = meeting.title.get_or_insert_with(|| notes.title.trim().to_owned());
            meeting.folder = Some(self.archive().create(&NewMeeting {
                id: &id,
                title,
                started_at: meeting.started_at,
                ended_at: meeting.ended_at,
                app: meeting.app.as_deref(),
                attendees: &meeting.attendees,
                location: meeting.location.as_deref(),
                event_link: meeting.event_link.as_deref(),
                tags: &notes.tags(),
                notes: &notes.markdown(),
                transcript: &notes.name_speakers(&transcript),
                jottings: &jottings,
            })?);
        }
        meeting.stage = Stage::Noted;
        self.library.save(&meeting)?;
        self.recording(meeting)
    }

    pub fn search(&self, query: String) -> Result<Vec<ArchivedMeeting>> {
        self.archive().search(&query)
    }

    /// What `search` finds, with every tag in use.
    pub fn browse(&self, query: String) -> Result<Listing> {
        self.archive().browse(&query)
    }

    pub fn read(&self, folder: String) -> Result<MeetingText> {
        self.archive().read(&folder)
    }

    pub fn save(&self, folder: String, notes: String, based_on: String) -> Result<Saved> {
        self.archive().write(&folder, &notes, &based_on)
    }

    /// Every folder that holds something about a past meeting: its notes first, then any recording
    /// and earlier versions Sift still keeps.
    pub fn folders(&self, folder: String) -> Result<Vec<String>> {
        let notes = self.archive().resolve(&folder)?;
        let mut folders = vec![notes];
        let all = self.archive().list()?;
        let id = all.iter().find(|m| m.folder == folder).and_then(|m| m.id.clone());
        // A folder duplicated in Finder shares its ID, and the other copy still needs the rest.
        let is_only_copy = id.is_none() || all.iter().filter(|m| m.id == id).count() == 1;
        if is_only_copy {
            if let Some(id) = id
                && self.library.load(&id).is_ok_and(|m| m.stage == Stage::Noted)
            {
                folders.push(self.library.dir(&id)?);
            }
            folders.push(self.versions.dir(&self.archive(), &folder)?);
        }
        folders.retain(|path| path.is_dir());
        Ok(folders.into_iter().map(|path| path.to_string_lossy().into_owned()).collect())
    }

    /// Permanently deletes a past meeting and everything Sift kept about it.
    pub fn delete(&self, folder: String) -> Result<()> {
        // Notes last, so a failure partway leaves the meeting listed and the deletion repeatable.
        for path in self.folders(folder)?.iter().rev().map(Path::new) {
            std::fs::remove_dir_all(path).at("delete", path)?;
        }
        Ok(())
    }

    /// Answers a question from past meetings, given what was already asked and answered.
    pub fn ask(&self, question: String, conversation: Vec<Exchange>) -> Result<Exchange> {
        ask::ask(
            self.assistant(),
            &self.model(),
            &self.owner(),
            &self.archive(),
            &question,
            &conversation,
        )
    }

    /// Every tag in use, most used first.
    pub fn tags(&self) -> Result<Vec<String>> {
        self.archive().tags()
    }

    /// Replaces a meeting's tags, and returns them as they were saved.
    pub fn set_tags(&self, folder: String, tags: Vec<String>) -> Result<Vec<String>> {
        let tags = tags::normalize_all(tags.iter().map(String::as_str));
        self.archive().set_tags(&folder, &tags)?;
        Ok(tags)
    }

    /// Suggests tags that suit a meeting. Does not save them.
    pub fn suggest_tags(&self, folder: String) -> Result<Vec<String>> {
        let archive = self.archive();
        let notes = archive.read(&folder)?.notes;
        let title = archive.meeting(&folder).map(|m| m.title).unwrap_or_default();
        notes::suggest_tags(self.assistant(), &self.model(), &title, &notes, &archive.tags()?)
    }

    pub fn revise(&self, folder: String, instruction: String) -> Result<MeetingText> {
        revise::revise(
            self.assistant(),
            &self.model(),
            &self.archive(),
            &self.versions,
            &folder,
            &instruction,
        )?;
        self.archive().read(&folder)
    }

    /// Writes a meeting's notes again with a template. Can be undone like any other revision.
    pub fn rewrite(&self, folder: String, template: String) -> Result<MeetingText> {
        let archive = self.archive();
        let current = archive.read(&folder)?;
        let transcript = current.transcript.clone().unwrap_or_default();
        let jottings = current.jottings.clone().unwrap_or_default();
        if transcript.trim().is_empty() && jottings.trim().is_empty() {
            return Err(SiftError::Meeting(
                "This meeting has no transcript to write notes from.".into(),
            ));
        }
        let meeting = archive.meeting(&folder);
        let source = Source {
            title: meeting.as_ref().map(|m| m.title.as_str()),
            started_at: meeting
                .as_ref()
                .and_then(|m| Timestamp::from_millisecond(m.started_at?).ok()),
            attendees: meeting.as_ref().map_or(&[], |m| &m.attendees),
            transcript: &transcript,
            jottings: &jottings,
        };
        let notes = notes::write(
            self.assistant(),
            &self.model(),
            &self.owner(),
            &source,
            &self.habits(Some(template))?,
        )?;
        revise::apply(&archive, &self.versions, &folder, current, notes.markdown())?;
        archive.read(&folder)
    }

    pub fn templates(&self) -> Result<Vec<Template>> {
        self.templates.list()
    }

    pub fn save_template(&self, replacing: Option<String>, template: Template) -> Result<()> {
        self.templates.save(replacing.as_deref(), template)
    }

    pub fn delete_template(&self, name: String) -> Result<()> {
        self.templates.delete(&name)
    }

    pub fn can_undo(&self, folder: String) -> bool {
        revise::can_undo(&self.archive(), &self.versions, &folder).unwrap_or(false)
    }

    pub fn undo(&self, folder: String) -> Result<MeetingText> {
        revise::undo(&self.archive(), &self.versions, &folder)?;
        self.archive().read(&folder)
    }

    pub fn is_installed(&self, provider: Provider) -> bool {
        self.setup(provider).is_installed()
    }

    pub fn status(&self, provider: Provider) -> Result<AssistantStatus> {
        self.setup(provider).status()
    }

    /// Runs the provider's own installer. Only call when the owner has just asked for it.
    pub fn install(&self, provider: Provider) -> Result<()> {
        self.setup(provider).install()
    }

    /// Opens the provider's sign-in page in the browser, and returns once the owner is done there.
    pub fn sign_in(&self, provider: Provider) -> Result<()> {
        self.setup(provider).sign_in()
    }

    /// A shell command for signing in with a code.
    pub fn sign_in_command(&self, provider: Provider) -> Result<String> {
        self.setup(provider).sign_in_command()
    }

    /// Whether an app can read past meetings through the `sift-mcp` at this path.
    pub fn is_connected(&self, app: ConnectedApp, server: String) -> Result<bool> {
        match app {
            ConnectedApp::ClaudeCode => self.claude_setup.is_connected_to(&server),
            ConnectedApp::ClaudeDesktop => claude_desktop::is_connected(&desktop_config(), &server),
            ConnectedApp::ChatGpt => self.codex_setup.is_connected_to(&server),
        }
    }

    /// Lets an app read past meetings. Only call when the owner has just asked for it.
    pub fn connect(&self, app: ConnectedApp, server: String) -> Result<()> {
        match app {
            ConnectedApp::ClaudeCode => self.claude_setup.connect_to(&server),
            ConnectedApp::ClaudeDesktop => claude_desktop::connect(&desktop_config(), &server),
            ConnectedApp::ChatGpt => self.codex_setup.connect_to(&server),
        }
    }

    /// Stops an install or sign-in that is still running.
    pub fn cancel_setup(&self) {
        self.claude_setup.cancel();
        self.codex_setup.cancel();
    }

    /// Stops every request, install and sign-in.
    pub fn cancel(&self) {
        self.claude.cancel();
        self.codex.cancel();
        self.cancel_setup();
    }
}

fn desktop_config() -> PathBuf {
    config::expand_home(Path::new(claude_desktop::CONFIG))
}

impl Engine {
    pub(crate) fn archive(&self) -> Archive {
        self.archive.read().held().clone()
    }

    /// A file next to config.toml, where Sift keeps its own state.
    pub(crate) fn data_file(&self, name: &str) -> PathBuf {
        self.config_path.with_file_name(name)
    }

    fn config(&self) -> Config {
        self.config.read().held().clone()
    }

    fn look_up_names(&self, attendees: &[String]) -> Result<bool> {
        let config = self.config();
        // Google is reached through the owner's Claude account.
        if !config.use_calendar || config.provider != Provider::Claude {
            return Ok(false);
        }
        let mut asked_for = self.asked_for.lock().held();
        let mut emails = names::missing(attendees, &self.names.book());
        emails.retain(|email| !asked_for.contains(email));
        emails.truncate(MOST_LOOKUPS);
        if emails.is_empty() {
            return Ok(false);
        }
        let found = directory::find_names(&self.claude, &emails)?;
        asked_for.extend(emails);
        let _saving = self.details.lock().held();
        let before = self.names.book();
        self.names.add(found)?;
        Ok(self.names.book() != before)
    }

    fn assistant(&self) -> &dyn Assistant {
        match self.config().provider {
            Provider::Claude => &self.claude,
            Provider::OpenAi => &self.codex,
        }
    }

    fn model(&self) -> String {
        let config = self.config();
        match config.provider {
            Provider::Claude => config.notes_model,
            Provider::OpenAi => config.openai_model,
        }
    }

    fn setup(&self, provider: Provider) -> &dyn Assistant {
        match provider {
            Provider::Claude => &self.claude_setup,
            Provider::OpenAi => &self.codex_setup,
        }
    }

    fn habits(&self, template: Option<String>) -> Result<Habits> {
        Ok(Habits { tags: self.archive().tags()?, templates: self.templates.list()?, template })
    }

    fn owner(&self) -> String {
        let name = self.config().owner_name.unwrap_or_default();
        let name = name.trim();
        if name.is_empty() { self.account_name.clone() } else { name.to_owned() }
    }

    fn recording(&self, meeting: Meeting) -> Result<Recording> {
        let dir = self.library.dir(&meeting.id)?;
        let path = |name: &str| dir.join(name).to_string_lossy().into_owned();
        Ok(Recording {
            mic_path: path("mic.caf"),
            call_path: path("call.caf"),
            id: meeting.id,
            app: meeting.app,
            title: meeting.title,
            started_at: meeting.started_at.as_millisecond(),
            stage: meeting.stage,
            folder: meeting.folder,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::claude::tests::{fake, runs};
    use crate::notes::tests::sample;
    use serde_json::json;

    /// `calendar` and `notes` are shell commands run in place of Claude's two answers.
    fn engine(dir: &Path, calendar: &str, notes: &str) -> Arc<Engine> {
        let reply = json!({ "structured_output": sample() });
        std::fs::write(dir.join("notes.json"), reply.to_string()).unwrap();
        fake(dir, &format!("if grep -q list_events args; then {calendar}; else {notes}; fi"));
        let config = format!(
            "notes_dir = \"{0}/Notes\"\nclaude_path = \"{0}/claude\"\nowner_name = \"Sean\"",
            dir.display()
        );
        std::fs::write(dir.join("config.toml"), config).unwrap();
        Engine::new(dir.to_string_lossy().into_owned(), "Someone".into()).unwrap()
    }

    fn transcribed(engine: &Engine) -> String {
        let id = engine.begin(Some("Zoom".into())).unwrap().id;
        engine.finish(id.clone(), false).unwrap();
        let word = |text: &str, start| Word { text: text.into(), start, end: start + 0.5 };
        let turns = [("a", 0.0), ("b", 5.0)].map(|(s, start)| Turn {
            speaker: s.into(),
            start,
            end: start + 1.0,
        });
        let saved = engine.save_transcript(
            id.clone(),
            vec![word("hello", 2.0)],
            vec![word("hi", 0.0), word("hey", 5.0)],
            turns.to_vec(),
        );
        assert_eq!(saved.unwrap().stage, Stage::Transcribed);
        id
    }

    #[test]
    fn a_recording_becomes_notes_in_the_folder() {
        let dir = tempfile::tempdir().unwrap();
        let event = r#"echo '{"structured_output":{"found":true,"title":"Weekly sync","location":"","link":"","attendees":[{"name":"Priya","email":"priya@acme.com"}]}}'"#;
        let engine = engine(dir.path(), event, "cat notes.json");
        let id = transcribed(&engine);
        let done = engine.write_notes(id.clone()).unwrap();
        assert_eq!(done.stage, Stage::Noted);
        assert!(engine.unfinished().unwrap().is_empty());

        let found = engine.search(String::new()).unwrap();
        assert_eq!((found[0].title.as_str(), found[0].attendees.len()), ("Weekly sync", 1));
        assert_eq!(done.folder.as_deref(), Some(found[0].folder.as_str()));
        assert_eq!(found[0].tags, ["website-launch"]);
        let text = engine.read(found[0].folder.clone()).unwrap();
        assert!(text.notes.starts_with("The launch moves to Friday."));
        let transcript = text.transcript.unwrap();
        assert!(transcript.contains("**Priya** 0:00\nhi") && transcript.contains("**Sean** 0:02"));

        engine.write_notes(id).unwrap();
        assert_eq!(runs(dir.path()), 2);
    }

    #[test]
    fn names_seen_in_the_call_replace_bare_addresses_everywhere() {
        let dir = tempfile::tempdir().unwrap();
        let event = r#"echo '{"structured_output":{"found":true,"title":"Sync","location":"","link":"","attendees":[{"name":"","email":"mleeds@acme.com"}]}}'"#;
        let engine = engine(dir.path(), event, "cat notes.json");
        let id = transcribed(&engine);
        engine.save_seen(id.clone(), vec!["Marc Leeds".into(), "Priya Shah".into()]).unwrap();
        engine.write_notes(id).unwrap();
        let input = std::fs::read_to_string(dir.path().join("input")).unwrap();
        assert!(input.contains("Marc Leeds <mleeds@acme.com>"));

        let names = |query: &str| {
            let found = engine.search(query.into()).unwrap();
            found.iter().map(|m| m.people[0].name.clone()).collect::<Vec<_>>()
        };
        assert_eq!(names("leeds marc"), ["Marc Leeds"]);
        assert_eq!(names("@marc-leeds friday"), ["Marc Leeds"]);
        assert_eq!(names("@acme.com"), ["Marc Leeds"]);
        assert!(names("@friday").is_empty() && names("@marc zebra").is_empty());
        engine.rename_person("mleeds@acme.com".into(), "Marcus Leeds".into()).unwrap();
        assert_eq!(names(""), ["Marcus Leeds"]);
        engine.rename_person("mleeds@acme.com".into(), String::new()).unwrap();
        assert_eq!(names(""), ["Mleeds"]);
    }

    #[test]
    fn bare_addresses_are_looked_up_once() {
        let dir = tempfile::tempdir().unwrap();
        let event = r#"echo '{"structured_output":{"found":true,"title":"Sync","location":"","link":"","attendees":[{"name":"","email":"pshah@acme.com"},{"name":"","email":"new@acme.com"},{"name":"Jo Park","email":"jo@acme.com"}]}}'"#;
        let people = r#"echo '{"structured_output":{"people":[{"email":"PShah@acme.com","name":"Priya Shah"},{"email":"other@acme.com","name":"Al Bo"}]}}'"#;
        let rest = format!(
            "if grep -q search_files args; then cp input asked; {people}; else cat notes.json; fi"
        );
        let engine = engine(dir.path(), event, &rest);
        let id = transcribed(&engine);
        engine.write_notes(id).unwrap();
        let asked = std::fs::read_to_string(dir.path().join("asked")).unwrap();
        assert_eq!(asked, "new@acme.com\npshah@acme.com");
        let people = engine.search(String::new()).unwrap().remove(0).people;
        let names: Vec<&str> = people.iter().map(|p| p.name.as_str()).collect();
        assert_eq!(names, ["Priya Shah", "New", "Jo Park"]);
        assert!(!engine.names.book().contains_key("other@acme.com"));
        assert!(!engine.find_names().unwrap());
        assert_eq!(runs(dir.path()), 3);

        std::fs::remove_file(dir.path().join("names.json")).unwrap();
        let relaunched = Engine::new(dir.path().to_string_lossy().into_owned(), "Someone".into());
        assert!(relaunched.unwrap().find_names().unwrap());
    }

    #[test]
    fn an_event_found_during_transcription_is_kept_and_not_looked_for_again() {
        let dir = tempfile::tempdir().unwrap();
        let event = r#"sleep 0.3; echo '{"structured_output":{"found":true,"title":"Weekly sync","location":"","link":"","attendees":[]}}'"#;
        let engine = engine(dir.path(), event, "cat notes.json");
        let id = engine.begin(None).unwrap().id;
        engine.finish(id.clone(), false).unwrap();
        std::thread::scope(|scope| {
            scope.spawn(|| engine.find_event(id.clone()).unwrap());
            while runs(dir.path()) == 0 {
                std::thread::sleep(Duration::from_millis(5));
            }
            let word = Word { text: "hello".into(), start: 0.0, end: 0.5 };
            engine.save_transcript(id.clone(), vec![word], vec![], vec![]).unwrap();
            let done = engine.write_notes(id.clone()).unwrap();
            assert_eq!((done.stage, done.title.as_deref()), (Stage::Noted, Some("Weekly sync")));
        });
        assert_eq!(runs(dir.path()), 2);
    }

    #[test]
    fn a_missing_event_is_looked_for_once_but_a_failed_search_is_repeated() {
        for (calendar, expected) in [
            (
                r#"echo '{"structured_output":{"found":false,"title":"","location":"","link":"","attendees":[]}}'"#,
                2,
            ),
            ("exit 1", 3),
        ] {
            let dir = tempfile::tempdir().unwrap();
            let engine = engine(dir.path(), calendar, "cat notes.json");
            let id = transcribed(&engine);
            engine.find_event(id.clone()).unwrap();
            engine.write_notes(id).unwrap();
            assert_eq!(runs(dir.path()), expected);
        }
    }

    #[test]
    fn typed_notes_reach_claude_and_stay_with_the_meeting() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "cat notes.json");
        let id = transcribed(&engine);
        engine.save_jottings(id.clone(), "- pricing??".into()).unwrap();
        let folder = engine.write_notes(id).unwrap().folder.unwrap();
        assert!(std::fs::read_to_string(dir.path().join("input")).unwrap().contains("pricing??"));
        assert_eq!(engine.read(folder).unwrap().jottings.as_deref(), Some("- pricing??"));
    }

    #[test]
    fn live_lines_separate_the_owner_and_drop_echo() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "exit 1");
        let word = |text: &str, start| Word { text: text.into(), start, end: start + 0.3 };
        let call = vec![word("ship", 0.0), word("it", 0.4), word("friday", 0.8)];
        let mic = [call.clone(), vec![word("agreed", 5.0)]].concat();
        let lines = engine.live_lines(mic, call, Clues::default());
        let lines: Vec<_> = lines.iter().map(|l| (l.is_owner, l.text.as_str())).collect();
        assert_eq!(lines, [(false, "ship it friday"), (true, "agreed")]);
    }

    fn said(voice: &str, start: f64) -> (Vec<Word>, Turn) {
        let word = |i: u8| {
            let start = start + f64::from(i);
            Word { text: "word".into(), start, end: start + 0.9 }
        };
        ((0..5).map(word).collect(), Turn { speaker: voice.into(), start, end: start + 5.0 })
    }

    #[test]
    fn voices_get_names_while_the_call_goes_on() {
        let dir = tempfile::tempdir().unwrap();
        let reply = r#"echo '{"structured_output":{"speakers":[{"label":"Speaker 2","name":"Marcus"},{"label":"Speaker 1","name":"Sean"},{"label":"Speaker 9","name":"Jo"}]}}'"#;
        let engine = engine(dir.path(), "exit 1", reply);
        let id = engine.begin(None).unwrap().id;
        let ((first, a), (second, b)) = (said("a", 0.0), said("b", 10.0));
        let call = [first, second].concat();
        let mut clues = Clues { turns: vec![a, b], ..Clues::default() };
        clues.names = engine.name_voices(id, vec![], call.clone(), clues.clone()).unwrap();
        assert_eq!(clues.names, [VoiceName { voice: "b".into(), name: "Marcus".into() }]);
        let lines = engine.live_lines(vec![], call, clues);
        let speakers: Vec<_> = lines.iter().map(|l| l.speaker.as_str()).collect();
        assert_eq!(speakers, ["Speaker 1", "Marcus"]);
        assert!(std::fs::read_to_string(dir.path().join("input")).unwrap().contains("Speaker 2"));
    }

    #[test]
    fn the_only_guest_is_named_without_asking() {
        let dir = tempfile::tempdir().unwrap();
        let event = r#"echo '{"structured_output":{"found":true,"title":"1:1","location":"","link":"","attendees":[{"name":"Sean Fisher","email":""},{"name":"Priya","email":""}]}}'"#;
        let engine = engine(dir.path(), event, "exit 1");
        let id = engine.begin(None).unwrap().id;
        engine.find_event(id.clone()).unwrap();
        let (call, turn) = said("a", 0.0);
        let clues = Clues { turns: vec![turn], ..Clues::default() };
        let names = engine.name_voices(id, vec![], call, clues).unwrap();
        assert_eq!(names, [VoiceName { voice: "a".into(), name: "Priya".into() }]);
    }

    #[test]
    fn the_finished_transcript_uses_the_names_the_call_app_showed() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "exit 1");
        let id = engine.begin(Some("Zoom".into())).unwrap().id;
        let shown = Presence { start: 0.0, unmuted: Some(vec!["Priya".into()]) };
        engine.save_presence(id.clone(), vec![shown]).unwrap();
        engine.finish(id.clone(), false).unwrap();
        let (call, turn) = said("a", 1.0);
        engine.save_transcript(id.clone(), vec![], call, vec![turn]).unwrap();
        assert!(engine.library.transcript(&id).unwrap().starts_with("**Priya** 0:01"));
    }

    #[test]
    fn rewriting_uses_the_chosen_template_and_can_be_undone() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "cat notes.json");
        let folder = engine.write_notes(transcribed(&engine)).unwrap().folder.unwrap();
        let revision = engine.read(folder.clone()).unwrap().revision;
        engine.save(folder.clone(), "my edits".into(), revision).unwrap();
        let rewritten = engine.rewrite(folder.clone(), "Standup".into()).unwrap();
        assert!(rewritten.notes.starts_with("The launch moves to Friday."));
        let input = std::fs::read_to_string(dir.path().join("input")).unwrap();
        assert!(input.contains(r#""use_template":"Standup""#) && input.contains("Blocked"));
        assert_eq!(engine.undo(folder).unwrap().notes, "my edits");
    }

    #[test]
    fn a_calendar_failure_does_not_stop_the_notes() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "cat notes.json");
        engine.write_notes(transcribed(&engine)).unwrap();
        assert_eq!(engine.search(String::new()).unwrap()[0].title, "Website launch");
    }

    #[test]
    fn a_failed_meeting_waits_and_can_be_retried() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "test -e online && cat notes.json");
        let id = transcribed(&engine);
        assert!(engine.write_notes(id.clone()).is_err());
        assert_eq!(engine.unfinished().unwrap().len(), 1);
        assert!(engine.search(String::new()).unwrap().is_empty());
        std::fs::write(dir.path().join("online"), "").unwrap();
        assert_eq!(engine.write_notes(id).unwrap().stage, Stage::Noted);
    }

    #[test]
    fn a_crash_after_writing_files_does_not_repeat_or_overwrite_them() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "cat notes.json");
        let id = transcribed(&engine);
        let folder = engine.write_notes(id.clone()).unwrap().folder.unwrap();
        let text = engine.read(folder.clone()).unwrap();
        engine.save(folder.clone(), "my edits".into(), text.revision).unwrap();

        let mut meeting = engine.library.load(&id).unwrap();
        meeting.stage = Stage::Transcribed;
        meeting.folder = None;
        engine.library.save(&meeting).unwrap();
        let before = runs(dir.path());
        assert_eq!(engine.write_notes(id).unwrap().folder, Some(folder.clone()));
        assert_eq!(runs(dir.path()), before);
        assert_eq!(engine.read(folder).unwrap().notes, "my edits");
    }

    #[test]
    fn earlier_versions_follow_a_folder_renamed_in_finder() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "cat notes.json");
        let folder = engine.write_notes(transcribed(&engine)).unwrap().folder.unwrap();
        let revision = engine.read(folder.clone()).unwrap().revision;
        engine.save(folder.clone(), "my edits".into(), revision).unwrap();
        engine.rewrite(folder.clone(), "Standup".into()).unwrap();
        let versions = engine.versions.dir(&engine.archive(), &folder).unwrap();
        // Where versions were kept before.
        std::fs::rename(&versions, dir.path().join("versions").join(&folder)).unwrap();
        assert!(engine.can_undo(folder.clone()));

        let notes = dir.path().join("Notes");
        std::fs::rename(notes.join(&folder), notes.join("Renamed")).unwrap();
        assert!(engine.can_undo("Renamed".into()));
        engine.delete("Renamed".into()).unwrap();
        assert_eq!(std::fs::read_dir(dir.path().join("versions")).unwrap().count(), 0);
    }

    #[test]
    fn deleting_removes_the_notes_recording_and_versions_of_one_meeting() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "cat notes.json");
        let keep = engine.write_notes(transcribed(&engine)).unwrap();
        let gone = engine.write_notes(transcribed(&engine)).unwrap();
        let folder = gone.folder.unwrap();
        let versions = engine.versions.dir(&engine.archive(), &folder).unwrap();
        std::fs::create_dir_all(&versions).unwrap();
        assert_eq!(engine.folders(folder.clone()).unwrap().len(), 3);

        engine.delete(folder.clone()).unwrap();
        assert!(!versions.exists());
        assert!(engine.library.load(&gone.id).is_err());
        assert!(engine.library.load(&keep.id).is_ok());
        assert_eq!(engine.search(String::new()).unwrap().len(), 1);
        assert!(engine.delete(folder).is_err());
        assert!(engine.delete("../meetings".into()).is_err());
    }

    #[test]
    fn a_duplicated_folder_keeps_the_shared_recording() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "cat notes.json");
        let done = engine.write_notes(transcribed(&engine)).unwrap();
        let notes = dir.path().join("Notes");
        std::fs::create_dir(notes.join("Copy")).unwrap();
        std::fs::copy(
            notes.join(done.folder.unwrap()).join("Notes.md"),
            notes.join("Copy/Notes.md"),
        )
        .unwrap();
        engine.delete("Copy".into()).unwrap();
        assert!(engine.library.load(&done.id).is_ok());
    }

    #[test]
    fn the_notes_folder_can_change_with_or_without_the_meetings() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "cat notes.json");
        engine.write_notes(transcribed(&engine)).unwrap();
        let count = || engine.search(String::new()).unwrap().len();
        let path = |name: &str| dir.path().join(name).to_string_lossy().into_owned();

        engine.change_notes_dir(path("Second"), true).unwrap();
        assert_eq!((count(), engine.notes_dir()), (1, path("Second")));
        assert!(!dir.path().join("Notes").exists());

        engine.change_notes_dir(path("Third"), false).unwrap();
        assert_eq!(count(), 0);
        engine.write_notes(transcribed(&engine)).unwrap();
        assert_eq!(count(), 1);

        let data = dir.path().to_string_lossy().into_owned();
        let reopened = Engine::new(data, "Someone".into()).unwrap();
        assert_eq!((reopened.notes_dir(), reopened.owner().as_str()), (path("Third"), "Sean"));
    }

    #[test]
    fn changed_preferences_apply_at_once_and_after_reopening() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "touch looked_up; exit 1", "cat notes.json");
        let path = dir.path().join("config.toml");
        let before = std::fs::read_to_string(&path).unwrap();
        engine.change_preferences(engine.preferences()).unwrap();
        assert_eq!(std::fs::read_to_string(&path).unwrap(), before);

        let new = Preferences {
            owner_name: "Priya".into(),
            notes_model: "haiku".into(),
            use_calendar: false,
            audio_retention_days: 30,
            ..engine.preferences()
        };
        engine.change_preferences(new.clone()).unwrap();
        let done = engine.write_notes(transcribed(&engine)).unwrap();
        let text = engine.read(done.folder.unwrap()).unwrap();
        assert!(text.transcript.unwrap().contains("**Priya** 0:02"));
        assert!(!dir.path().join("looked_up").exists());
        let args = std::fs::read_to_string(dir.path().join("args")).unwrap();
        assert!(args.contains("--model\nhaiku\n"));

        let data = dir.path().to_string_lossy().into_owned();
        assert_eq!(Engine::new(data, "Someone".into()).unwrap().preferences(), new);
    }

    #[test]
    fn a_blank_name_falls_back_to_the_account() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "exit 1");
        let new = Preferences { owner_name: " ".into(), ..engine.preferences() };
        engine.change_preferences(new).unwrap();
        assert_eq!(engine.owner(), "Someone");
    }

    #[test]
    fn chatgpt_writes_the_notes_when_chosen_and_claude_is_left_alone() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "exit 1");
        crate::codex::tests::answering(dir.path(), &serde_json::to_value(sample()).unwrap());
        let new = Preferences {
            provider: Provider::OpenAi,
            openai_model: "gpt-x".into(),
            codex_path: dir.path().join("codex-command").to_string_lossy().into_owned(),
            ..engine.preferences()
        };
        engine.change_preferences(new.clone()).unwrap();
        assert_eq!(engine.preferences(), new);
        let id = transcribed(&engine);
        assert_eq!(engine.write_notes(id).unwrap().stage, Stage::Noted);
        assert_eq!(runs(dir.path()), 0);
        let args = std::fs::read_to_string(dir.path().join("args")).unwrap();
        assert!(args.contains("--model\ngpt-x\n"));
    }

    #[test]
    fn a_new_claude_path_is_used_at_once() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", r#"echo '{"loggedIn":true}'"#);
        assert_eq!(engine.status(Provider::Claude).unwrap(), AssistantStatus::Ready);
        let working = engine.preferences();
        let wrong = Preferences { claude_path: "/nope/claude".into(), ..working.clone() };
        engine.change_preferences(wrong).unwrap();
        assert!(engine.status(Provider::Claude).is_err());
        engine.change_preferences(working).unwrap();
        assert_eq!(engine.status(Provider::Claude).unwrap(), AssistantStatus::Ready);
    }

    #[test]
    fn a_recording_without_a_transcript_cannot_have_notes() {
        let dir = tempfile::tempdir().unwrap();
        let engine = engine(dir.path(), "exit 1", "exit 1");
        let id = engine.begin(None).unwrap().id;
        assert!(engine.write_notes(id.clone()).is_err());
        let empty = engine.save_transcript(id.clone(), vec![], vec![], vec![]).unwrap();
        assert_eq!(empty.stage, Stage::Empty);
        assert_eq!(engine.write_notes(id).unwrap().stage, Stage::Empty);
        assert_eq!(runs(dir.path()), 0);
    }
}
