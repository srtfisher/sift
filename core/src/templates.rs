//! What notes should cover for each kind of meeting. One Markdown file per template.

use crate::archive::file_name;
use crate::error::{PathContext, Result, SiftError, write_atomically};
use serde::Serialize;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, PartialEq, Serialize, uniffi::Record)]
pub struct Template {
    pub name: String,
    pub instructions: String,
}

const DEFAULTS: &[(&str, &str)] = &[
    (
        "One-on-one",
        "For a regular conversation between two people who work together, such as a manager and a \
         report.\n\nAdd a \"Feedback\" section for feedback given in either direction, and a \
         \"Growth\" section for goals and career topics.",
    ),
    (
        "Client call",
        "For a call with a client, customer or partner.\n\nAdd a \"What they need\" section with \
         their requests and concerns, in their words where possible, and a \"Scope, dates and \
         money\" section for anything said about those.",
    ),
    (
        "Interview",
        "For interviewing a job candidate.\n\nAdd a \"Background\" section, a \"Strengths\" section \
         and a \"Concerns\" section, each tied to what the candidate said, and a \"Their \
         questions\" section. Do not recommend whether to hire.",
    ),
    (
        "Standup",
        "For a short, regular status meeting.\n\nAdd an \"Updates\" section with one line per \
         person, starting with their name, and a \"Blocked\" section. Keep everything else to a \
         minimum.",
    ),
    (
        "Brainstorm",
        "For a session that explores ideas more than it decides.\n\nAdd an \"Ideas\" section with \
         each idea and who raised it, and a \"Worth exploring\" section for the ones people were \
         drawn to.",
    ),
];

pub struct Templates {
    root: PathBuf,
}

impl Templates {
    /// Writes the starting templates the first time, so deleting them later sticks.
    pub fn open(data_dir: &Path) -> Result<Self> {
        let templates = Self { root: data_dir.join("templates") };
        if !templates.root.exists() {
            std::fs::create_dir_all(&templates.root).at("create", &templates.root)?;
            for (name, instructions) in DEFAULTS {
                let (name, instructions) = (name.to_string(), instructions.to_string());
                templates.save(None, Template { name, instructions })?;
            }
        }
        Ok(templates)
    }

    pub fn list(&self) -> Result<Vec<Template>> {
        let mut templates: Vec<Template> = std::fs::read_dir(&self.root)
            .at("read", &self.root)?
            .flatten()
            .filter_map(|entry| {
                let name = entry.file_name().to_str()?.strip_suffix(".md")?.to_owned();
                let instructions = std::fs::read_to_string(entry.path()).ok()?.trim().to_owned();
                (!name.starts_with('.')).then_some(Template { name, instructions })
            })
            .collect();
        templates.sort_by_key(|t| t.name.to_lowercase());
        Ok(templates)
    }

    /// Saves a template, in place of `replacing` when the owner edited an existing one.
    pub fn save(&self, replacing: Option<&str>, template: Template) -> Result<()> {
        if template.name.trim().is_empty() || template.instructions.trim().is_empty() {
            return Err(SiftError::Config("Give the template a name and instructions.".into()));
        }
        let path = self.path(&template.name);
        let old = replacing.map(|name| self.path(name));
        let is_same_file = old.as_ref().is_some_and(
            |old| matches!((old.canonicalize(), path.canonicalize()), (Ok(a), Ok(b)) if a == b),
        );
        if path.exists() && !is_same_file {
            return Err(SiftError::Config("Another template already has that name.".into()));
        }
        // Renaming first keeps a change of capital letters from deleting the file it just wrote.
        if let Some(old) = old.filter(|old| old.exists()) {
            std::fs::rename(&old, &path).at("rename", &old)?;
        }
        write_atomically(&path, &format!("{}\n", template.instructions.trim()))
    }

    pub fn delete(&self, name: &str) -> Result<()> {
        let path = self.path(name);
        std::fs::remove_file(&path).at("delete", &path)
    }

    fn path(&self, name: &str) -> PathBuf {
        self.root.join(format!("{}.md", file_name(name)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn template(name: &str, instructions: &str) -> Template {
        Template { name: name.into(), instructions: instructions.into() }
    }

    fn names(templates: &Templates) -> Vec<String> {
        templates.list().unwrap().into_iter().map(|t| t.name).collect()
    }

    #[test]
    fn starts_with_a_few_and_remembers_deletions() {
        let dir = tempfile::tempdir().unwrap();
        let templates = Templates::open(dir.path()).unwrap();
        assert_eq!(
            names(&templates),
            ["Brainstorm", "Client call", "Interview", "One-on-one", "Standup"]
        );
        for name in names(&templates) {
            templates.delete(&name).unwrap();
        }
        assert!(names(&Templates::open(dir.path()).unwrap()).is_empty());
    }

    #[test]
    fn edits_renames_and_refuses_clashes() {
        let dir = tempfile::tempdir().unwrap();
        let templates = Templates::open(dir.path()).unwrap();
        templates.save(Some("Standup"), template("standup", "shorter")).unwrap();
        templates.save(Some("Interview"), template("Candidate", "new")).unwrap();
        assert_eq!(
            names(&templates),
            ["Brainstorm", "Candidate", "Client call", "One-on-one", "standup"]
        );
        assert_eq!(templates.list().unwrap()[4].instructions, "shorter");
        assert!(templates.save(None, template("Candidate", "x")).is_err());
        assert!(templates.save(Some("standup"), template("Candidate", "x")).is_err());
        assert!(templates.save(None, template(" ", "x")).is_err());
        assert!(templates.save(None, template("x", "")).is_err());
        templates.save(None, template("../../Escape", "x")).unwrap();
        assert!(dir.path().join("templates/Escape.md").exists());
    }
}
