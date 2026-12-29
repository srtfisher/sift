//! Full names for people the calendar only gives an email address for, kept by address.

use crate::error::{PathContext, Result, SiftError, write_atomically};
use crate::people::{self, Person};
use crate::plain_name::plain_name;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};

const FILE: &str = "names.json";

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Known {
    name: String,
    /// Typed by the owner, so it wins over the calendar and is never replaced by a guess.
    typed: bool,
}

pub type Book = BTreeMap<String, Known>;

#[derive(Clone)]
pub struct Names {
    path: PathBuf,
}

impl Names {
    pub fn new(data_dir: &Path) -> Self {
        Self { path: data_dir.join(FILE) }
    }

    /// Empty when the file is missing or damaged, because meetings can be shown without it.
    pub fn book(&self) -> Book {
        self.load().unwrap_or_default()
    }

    /// Uses this name for an address from now on. An empty one goes back to what Sift knew.
    pub fn set(&self, email: &str, name: &str) -> Result<()> {
        let mut book = self.load()?;
        let email = email.trim().to_lowercase();
        match people::clean(name) {
            name if name.is_empty() => book.remove(&email),
            name => book.insert(email, Known { name, typed: true }),
        };
        self.save(&book)
    }

    /// Remembers the names seen in a call that can only belong to one of its attendees.
    pub fn learn(&self, attendees: &[String], seen: &[String]) -> Result<()> {
        let mut book = self.load()?;
        let before = book.clone();
        for (email, name) in match_up(attendees, seen) {
            if !book.get(&email).is_some_and(|known| known.typed) {
                book.insert(email, Known { name, typed: false });
            }
        }
        if book == before { Ok(()) } else { self.save(&book) }
    }

    /// Remembers names that were looked up, for addresses that have none yet.
    pub fn add(&self, found: Vec<(String, String)>) -> Result<()> {
        let mut book = self.load()?;
        for (email, name) in found {
            if let Some(name) = full_name(&name) {
                book.entry(email).or_insert(Known { name, typed: false });
            }
        }
        self.save(&book)
    }

    fn load(&self) -> Result<Book> {
        let json = match std::fs::read(&self.path) {
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(Book::new()),
            json => json.at("read", &self.path)?,
        };
        serde_json::from_slice(&json)
            .map_err(|e| SiftError::Files(format!("{} is damaged: {e}", self.path.display())))
    }

    fn save(&self, book: &Book) -> Result<()> {
        let json = serde_json::to_string_pretty(book).expect("names are always valid JSON");
        write_atomically(&self.path, &json)
    }
}

/// Puts the names we know into attendees in their stored form.
pub fn fill(attendees: &[String], book: &Book) -> Vec<String> {
    let named = |attendee: &String| {
        let email = Person::parse(attendee)?.email?;
        let known = book.get(&email)?;
        if known.typed || people::is_email(attendee.trim()) {
            people::format(&known.name, &email)
        } else {
            None
        }
    };
    attendees.iter().map(|a| named(a).unwrap_or_else(|| plain(a))).collect()
}

/// Meetings saved by older versions have names as the calendar gave them.
fn plain(attendee: &str) -> String {
    match attendee.rsplit_once(" <") {
        Some((name, email)) => format!("{} <{email}", plain_name(name)),
        None => plain_name(attendee),
    }
}

/// The addresses of attendees who have no name.
pub fn missing<'a>(attendees: impl IntoIterator<Item = &'a String>, book: &Book) -> Vec<String> {
    let emails: BTreeSet<String> = attendees
        .into_iter()
        .filter(|a| people::is_email(a.trim()))
        .map(|a| a.trim().to_lowercase())
        .filter(|email| !book.contains_key(email))
        .collect();
    emails.into_iter().collect()
}

fn match_up(attendees: &[String], seen: &[String]) -> Vec<(String, String)> {
    let emails: BTreeSet<String> =
        attendees.iter().filter_map(|a| Person::parse(a)?.email).collect();
    let names: BTreeSet<String> = seen.iter().filter_map(|name| full_name(name)).collect();
    let mut found = Vec::new();
    for email in &emails {
        let mut fitting = names.iter().filter(|name| fits(email, name));
        let (Some(name), None) = (fitting.next(), fitting.next()) else { continue };
        if emails.iter().filter(|email| fits(email, name)).count() == 1 {
            found.push((email.clone(), name.clone()));
        }
    }
    found
}

/// Drops what people add to their name in a call, as in "Priya Shah (she/her) | Acme".
fn full_name(seen: &str) -> Option<String> {
    let seen = plain_name(seen);
    let name = seen.split(['(', '[']).next()?.split(" - ").next()?;
    let name = people::clean(name);
    let is_word = |word: &str| word.chars().any(char::is_alphabetic);
    let is_full = name.split(' ').count() > 1 && name.split(' ').all(is_word);
    (is_full && !name.contains([',', '@'])).then_some(name)
}

/// Whether an address looks like it was made from a name: marc@, mleeds@ or marc.leeds@.
fn fits(email: &str, name: &str) -> bool {
    let plain = |text: &str| -> String {
        text.chars().filter(|c| c.is_alphanumeric()).flat_map(char::to_lowercase).collect()
    };
    let user = plain(email.split(['@', '+']).next().unwrap_or_default());
    let words: Vec<String> = name.split(' ').map(plain).collect();
    let (Some(first), Some(last)) = (words.first(), words.last()) else { return false };
    let initial = |word: &str| word.chars().take(1).collect::<String>();
    [
        first.clone(),
        last.clone(),
        format!("{first}{last}"),
        format!("{last}{first}"),
        format!("{}{last}", initial(first)),
        format!("{first}{}", initial(last)),
        format!("{last}{}", initial(first)),
    ]
    .contains(&user)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn list(items: &[&str]) -> Vec<String> {
        items.iter().map(|i| i.to_string()).collect()
    }

    fn matched(attendees: &[&str], seen: &[&str]) -> Vec<String> {
        let found = match_up(&list(attendees), &list(seen));
        found.into_iter().map(|(email, name)| format!("{name} <{email}>")).collect()
    }

    #[test]
    fn matches_names_to_the_usual_kinds_of_address() {
        let seen = ["Marc Leeds (he/him)", "Shah, Priya | Acme", "Jo Park", "iPhone", "Sam"];
        let emails = ["mleeds@a.com", "priya@a.com", "jo.park+cal@a.com", "sam@a.com"];
        assert_eq!(
            matched(&emails, &seen),
            [
                "Jo Park <jo.park+cal@a.com>",
                "Marc Leeds <mleeds@a.com>",
                "Priya Shah <priya@a.com>"
            ]
        );
    }

    #[test]
    fn leaves_out_anyone_it_cannot_be_sure_of() {
        assert!(matched(&["sam@a.com"], &["Sam Lee", "Sam Cole"]).is_empty());
        assert!(matched(&["sam@a.com", "slee@a.com"], &["Sam Lee"]).is_empty());
        assert!(matched(&["ml@a.com"], &["Marcus Lee"]).is_empty());
    }

    #[test]
    fn a_typed_name_wins_until_it_is_cleared() {
        let dir = tempfile::tempdir().unwrap();
        let names = Names::new(dir.path());
        let stored = list(&["mleeds@a.com", "P. Shah <pshah@a.com>"]);
        let filled = || fill(&stored, &names.book());
        assert_eq!(filled(), stored);

        names.learn(&stored, &list(&["Marc Leeds", "Priya Shah"])).unwrap();
        assert_eq!(filled(), ["Marc Leeds <mleeds@a.com>", "P. Shah <pshah@a.com>"]);

        names.set("MLeeds@a.com", " Marcus  <Leeds> ").unwrap();
        names.set("pshah@a.com", "Priya Shah").unwrap();
        names.learn(&stored, &list(&["Marc Leeds"])).unwrap();
        assert_eq!(filled(), ["Marcus Leeds <mleeds@a.com>", "Priya Shah <pshah@a.com>"]);

        names.set("mleeds@a.com", " ").unwrap();
        names.set("pshah@a.com", "").unwrap();
        assert_eq!(filled(), stored);
    }

    #[test]
    fn saved_attendees_lose_companies_and_pronouns() {
        let stored =
            list(&["Priya Shah | Acme <priya@a.com>", "Jo Park (they/them)", "mleeds@a.com"]);
        assert_eq!(
            fill(&stored, &Book::new()),
            ["Priya Shah <priya@a.com>", "Jo Park", "mleeds@a.com"]
        );
    }

    #[test]
    fn a_damaged_file_is_ignored_but_never_replaced() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join(FILE), "{").unwrap();
        let names = Names::new(dir.path());
        assert!(names.book().is_empty());
        assert!(names.set("a@b.co", "Al Bo").is_err());
        assert_eq!(std::fs::read_to_string(dir.path().join(FILE)).unwrap(), "{");
    }
}
