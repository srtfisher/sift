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
         report.\n\nSections:\n\
         - Updates: what each of them has been working on, and how it is going\n\
         - Problems: what is in the way or worrying them, and what was suggested\n\
         - Feedback: feedback given in either direction, close to how it was said\n\
         - Growth: goals, career and development topics\n\n\
         Say who each point came from. Leave out personal chat unless it changes something at work.",
    ),
    (
        "Client call",
        "For a call with an existing client, customer or partner.\n\nSections:\n\
         - What they need: their requests, concerns and complaints, in their words where possible\n\
         - What we told them: answers, status and anything promised\n\
         - Scope, dates and money: anything said about those, with the exact figures\n\n\
         Treat anything we promised as an action item, with its date.",
    ),
    (
        "Sales call",
        "For a call with someone deciding whether to buy from us or work with us.\n\nSections:\n\
         - Their situation: who they are, what they use today and what set off the search\n\
         - Problems to solve: what is not working for them, in their words where possible\n\
         - What they asked: their questions and objections, and how each was answered\n\
         - Buying: budget, timing, who else decides and who else they are considering\n\n\
         Do not judge how likely the deal is.",
    ),
    (
        "Customer interview",
        "For a research conversation with a customer or user about how they work.\n\nSections:\n\
         - About them: their role, team and what they use our product for\n\
         - How they work today: the steps and tools they described\n\
         - Pain points: what is slow, confusing or missing, with the example they gave\n\
         - Reactions: what they said about anything they were shown or asked about\n\
         - Quotes: up to five things they said that are worth repeating word for word\n\n\
         Report what they said, not what it means for us.",
    ),
    (
        "Interview",
        "For interviewing a job candidate.\n\nSections:\n\
         - Background: their experience and why they are looking\n\
         - Strengths: what they did well, tied to what they said\n\
         - Concerns: gaps and weak or vague answers, tied to what they said\n\
         - Their questions: what they asked us, and what they want from the role\n\n\
         Do not recommend whether to hire.",
    ),
    (
        "Standup",
        "For a short, regular status meeting.\n\nSections:\n\
         - Updates: one line per person, starting with their name: what they finished and what is \
         next\n\
         - Blocked: who is waiting on what, and from whom\n\n\
         Keep everything else to a minimum.",
    ),
    (
        "Planning",
        "For deciding what a team will work on next, such as sprint, quarter or roadmap planning.\n\n\
         Sections:\n\
         - Committed: what the team took on, with the person responsible and any estimate\n\
         - Left out: what was pushed back or dropped, and why\n\
         - Risks: dependencies, unknowns and anything that could move a date\n\n\
         Put the priorities that were agreed under decisions.",
    ),
    (
        "Kickoff",
        "For the first meeting of a project.\n\nSections:\n\
         - Goals: what the project is for and how success will be judged\n\
         - Scope: what is included and what was ruled out\n\
         - Who does what: roles and who the contact is for each side\n\
         - Timeline: milestones and dates\n\
         - Risks: concerns and things nobody knows yet",
    ),
    (
        "Retrospective",
        "For looking back on a sprint, project or launch.\n\nSections:\n\
         - Went well: what to keep doing\n\
         - Went badly: what hurt, with the example given\n\
         - Changes to try: what the team agreed to do differently\n\n\
         Do not say who was at fault.",
    ),
    (
        "Incident review",
        "For going over an outage or something else that went wrong.\n\nSections:\n\
         - What happened: the timeline, with times, and who was affected\n\
         - Causes: what led to it and why it was not caught sooner\n\
         - What worked: what limited the damage\n\
         - Fixes: what has already changed and what is planned\n\n\
         Describe what systems and processes did, not who was at fault.",
    ),
    (
        "Design review",
        "For going over a proposal, such as a technical design, a product spec or mockups.\n\n\
         Sections:\n\
         - Proposal: what was presented, in a few lines\n\
         - Feedback: each concern or suggestion, who raised it, and what was said in reply\n\
         - Alternatives: other approaches that came up, and why each was or was not taken\n\n\
         Put what was approved or sent back under decisions.",
    ),
    (
        "Brainstorm",
        "For a session that explores ideas more than it decides.\n\nSections:\n\
         - Ideas: each idea in a line, with who raised it\n\
         - Worth exploring: the ones people were drawn to, and why\n\
         - Set aside: ideas that were ruled out, and why\n\n\
         Keep ideas that went nowhere, but do not turn an idea into a decision or an action item \
         unless someone agreed to it.",
    ),
];

/// The starting templates as first shipped. A copy the owner never edited is replaced by today's.
const RETIRED: &[(&str, &str)] = &[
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

/// The starting templates this folder has already been given, one name per line.
const OFFERED: &str = ".offered";

pub struct Templates {
    root: PathBuf,
}

impl Templates {
    /// Writes the starting templates once each, so deleting one later sticks.
    pub fn open(data_dir: &Path) -> Result<Self> {
        let templates = Self { root: data_dir.join("templates") };
        let offered_path = templates.root.join(OFFERED);
        let offered = if !templates.root.exists() {
            std::fs::create_dir_all(&templates.root).at("create", &templates.root)?;
            String::new()
        } else if let Ok(offered) = std::fs::read_to_string(&offered_path) {
            offered
        } else {
            templates.refresh_retired()?;
            RETIRED.iter().map(|(name, _)| format!("{name}\n")).collect()
        };
        let new: Vec<_> =
            DEFAULTS.iter().filter(|(name, _)| !offered.lines().any(|l| l == *name)).collect();
        for (name, instructions) in &new {
            if !templates.path(name).exists() {
                let (name, instructions) = (name.to_string(), instructions.to_string());
                templates.save(None, Template { name, instructions })?;
            }
        }
        if !new.is_empty() {
            let names: String = new.iter().map(|(name, _)| format!("{name}\n")).collect();
            write_atomically(&offered_path, &format!("{offered}{names}"))?;
        }
        Ok(templates)
    }

    fn refresh_retired(&self) -> Result<()> {
        for (name, was) in RETIRED {
            let path = self.path(name);
            let now =
                DEFAULTS.iter().find(|(n, _)| n == name).map(|(_, instructions)| instructions);
            let unedited = std::fs::read_to_string(&path).is_ok_and(|text| text.trim() == *was);
            if let (true, Some(now)) = (unedited, now) {
                write_atomically(&path, &format!("{now}\n"))?;
            }
        }
        Ok(())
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
        let mut defaults: Vec<&str> = DEFAULTS.iter().map(|(name, _)| *name).collect();
        defaults.sort();
        assert_eq!(names(&templates), defaults);
        for name in names(&templates) {
            templates.delete(&name).unwrap();
        }
        assert!(names(&Templates::open(dir.path()).unwrap()).is_empty());
    }

    #[test]
    fn an_older_folder_gains_the_new_templates_and_keeps_the_owners_edits() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().join("templates");
        std::fs::create_dir_all(&root).unwrap();
        for (name, instructions) in RETIRED.iter().filter(|(name, _)| *name != "Brainstorm") {
            std::fs::write(root.join(format!("{name}.md")), format!("{instructions}\n")).unwrap();
        }
        std::fs::write(root.join("Standup.md"), "mine\n").unwrap();

        let templates = Templates::open(dir.path()).unwrap();
        let instructions = |name: &str| {
            templates.list().unwrap().into_iter().find(|t| t.name == name).map(|t| t.instructions)
        };
        assert_eq!(instructions("Standup").unwrap(), "mine");
        assert!(instructions("One-on-one").unwrap().contains("- Problems:"));
        assert!(instructions("Retrospective").is_some());
        assert!(instructions("Brainstorm").is_none());
    }

    #[test]
    fn edits_renames_and_refuses_clashes() {
        let dir = tempfile::tempdir().unwrap();
        let templates = Templates::open(dir.path()).unwrap();
        templates.save(Some("Standup"), template("standup", "shorter")).unwrap();
        templates.save(Some("Interview"), template("Candidate", "new")).unwrap();
        let all = templates.list().unwrap();
        assert!(all.iter().any(|t| t.name == "Candidate" && t.instructions == "new"));
        assert!(all.iter().any(|t| t.name == "standup" && t.instructions == "shorter"));
        assert!(!all.iter().any(|t| t.name == "Standup" || t.name == "Interview"));
        assert!(templates.save(None, template("Candidate", "x")).is_err());
        assert!(templates.save(Some("standup"), template("Candidate", "x")).is_err());
        assert!(templates.save(None, template(" ", "x")).is_err());
        assert!(templates.save(None, template("x", "")).is_err());
        templates.save(None, template("../../Escape", "x")).unwrap();
        assert!(dir.path().join("templates/Escape.md").exists());
    }
}
