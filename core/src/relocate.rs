//! Changes where notes are kept, moving either every existing meeting or none of them.

use crate::archive::Archive;
use crate::error::{PathContext, Result, SiftError, write_atomically};
use std::path::{Path, PathBuf};

struct Moved {
    from: PathBuf,
    to: PathBuf,
    /// Copied to another disk, so the original is still in place.
    copied: bool,
}

pub fn check(old: &Path, new: &Path) -> Result<()> {
    if !new.is_absolute() {
        return Err(SiftError::Config("Choose a full folder path.".into()));
    }
    std::fs::create_dir_all(new).at("create", new)?;
    let new = new.canonicalize().at("open", new)?;
    if old.canonicalize().is_ok_and(|old| new.starts_with(old)) {
        return Err(SiftError::Config("Choose a folder outside the current notes folder.".into()));
    }
    // Finds out now, rather than after the next meeting, that the folder cannot be written to.
    let probe = new.join(".sift-check");
    std::fs::write(&probe, "").at("write to", &new)?;
    std::fs::remove_file(&probe).at("write to", &new)
}

/// Moves every meeting, then runs `commit`. If anything fails, puts everything back.
pub fn move_meetings(old: &Path, new: &Path, commit: impl FnOnce() -> Result<()>) -> Result<()> {
    let folders: Vec<String> =
        Archive::new(old).list()?.into_iter().map(|meeting| meeting.folder).collect();
    if let Some(taken) = folders.iter().find(|name| new.join(name).symlink_metadata().is_ok()) {
        return Err(SiftError::Files(format!(
            "The new folder already has something named \"{taken}\". Nothing was moved."
        )));
    }
    let mut moved = Vec::new();
    let result = folders
        .iter()
        .try_for_each(|name| {
            moved.push(move_folder(&old.join(name), &new.join(name))?);
            Ok(())
        })
        .and_then(|()| commit());
    if let Err(error) = result {
        for item in moved.iter().rev() {
            let undone = if item.copied {
                std::fs::remove_dir_all(&item.to)
            } else {
                std::fs::rename(&item.to, &item.from)
            };
            if undone.is_err() {
                return Err(SiftError::Files(format!(
                    "{error} Some meetings could not be put back and are in {}.",
                    new.display()
                )));
            }
        }
        return Err(error);
    }
    for item in moved.iter().filter(|item| item.copied) {
        let _ = std::fs::remove_dir_all(&item.from);
    }
    // Succeeds only when nothing else was in there.
    let _ = std::fs::remove_dir(old);
    Ok(())
}

fn move_folder(from: &Path, to: &Path) -> Result<Moved> {
    let copied = match std::fs::rename(from, to) {
        Ok(()) => false,
        Err(e) if e.kind() == std::io::ErrorKind::CrossesDevices => {
            copy_folder(from, to).inspect_err(|_| {
                let _ = std::fs::remove_dir_all(to);
            })?;
            true
        }
        Err(e) => return Err(e).at("move", from),
    };
    Ok(Moved { from: from.to_owned(), to: to.to_owned(), copied })
}

fn copy_folder(from: &Path, to: &Path) -> Result<()> {
    std::fs::create_dir(to).at("create", to)?;
    for entry in std::fs::read_dir(from).at("read", from)? {
        let entry = entry.at("read", from)?;
        let (source, target) = (entry.path(), to.join(entry.file_name()));
        let kind = entry.file_type().at("read", &source)?;
        if kind.is_dir() {
            copy_folder(&source, &target)?;
        } else if kind.is_symlink() {
            let link = std::fs::read_link(&source).at("read", &source)?;
            std::os::unix::fs::symlink(link, &target).at("copy", &source)?;
        } else {
            std::fs::copy(&source, &target).at("copy", &source)?;
        }
    }
    Ok(())
}

/// Changes only `notes_dir`, keeping the owner's other settings and comments.
pub fn save_setting(config: &Path, notes_dir: &Path) -> Result<()> {
    let text = match std::fs::read_to_string(config) {
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => String::new(),
        text => text.at("read", config)?,
    };
    let mut document: toml_edit::DocumentMut = text
        .parse()
        .map_err(|e| SiftError::Config(format!("{} is not valid: {e}", config.display())))?;
    let path = notes_dir
        .to_str()
        .ok_or_else(|| SiftError::Config("That folder's name can't be saved.".into()))?;
    document["notes_dir"] = toml_edit::value(path);
    write_atomically(config, &document.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn folders() -> (tempfile::TempDir, PathBuf, PathBuf) {
        let dir = tempfile::tempdir().unwrap();
        let (old, new) = (dir.path().join("Old"), dir.path().join("New"));
        for name in ["A", "B"] {
            std::fs::create_dir_all(old.join(name).join("Files")).unwrap();
            std::fs::write(old.join(name).join("Notes.md"), name).unwrap();
            std::fs::write(old.join(name).join("Files/extra.txt"), "x").unwrap();
        }
        std::fs::create_dir(&new).unwrap();
        (dir, old, new)
    }

    fn names(dir: &Path) -> Vec<String> {
        let mut names: Vec<String> = std::fs::read_dir(dir)
            .into_iter()
            .flatten()
            .map(|e| e.unwrap().file_name().into_string().unwrap())
            .collect();
        names.sort();
        names
    }

    #[test]
    fn moves_every_meeting_with_its_files() {
        let (_dir, old, new) = folders();
        move_meetings(&old, &new, || Ok(())).unwrap();
        assert_eq!(names(&new), ["A", "B"]);
        assert!(new.join("A/Files/extra.txt").exists());
        assert!(!old.exists());
    }

    #[test]
    fn leaves_other_files_where_they_are() {
        let (_dir, old, new) = folders();
        std::fs::write(old.join("mine.txt"), "x").unwrap();
        move_meetings(&old, &new, || Ok(())).unwrap();
        assert_eq!(names(&old), ["mine.txt"]);
    }

    #[test]
    fn a_name_clash_moves_nothing() {
        let (_dir, old, new) = folders();
        std::fs::write(new.join("B"), "theirs").unwrap();
        assert!(move_meetings(&old, &new, || Ok(())).is_err());
        assert_eq!((names(&old).len(), names(&new).len()), (2, 1));
    }

    #[test]
    fn a_failure_at_the_end_puts_everything_back() {
        let (_dir, old, new) = folders();
        let failed = move_meetings(&old, &new, || Err(SiftError::Config("no".into())));
        assert!(failed.is_err());
        assert_eq!(names(&old), ["A", "B"]);
        assert!(names(&new).is_empty());
    }

    #[test]
    fn copies_whole_folders_for_other_disks() {
        let (_dir, old, new) = folders();
        std::os::unix::fs::symlink("Notes.md", old.join("A/link")).unwrap();
        copy_folder(&old.join("A"), &new.join("A")).unwrap();
        assert_eq!(names(&new.join("A")), ["Files", "Notes.md", "link"]);
        assert!(new.join("A/link").symlink_metadata().unwrap().is_symlink());
    }

    /// Set SIFT_OTHER_DISK to a folder on another disk to run this.
    #[test]
    fn moves_to_another_disk_and_back_out_of_a_failure() {
        let Some(disk) = std::env::var_os("SIFT_OTHER_DISK") else { return };
        let (_dir, old, _) = folders();
        let new = Path::new(&disk).join("Sift");
        std::fs::create_dir_all(&new).unwrap();
        assert!(move_meetings(&old, &new, || Err(SiftError::Config("no".into()))).is_err());
        assert_eq!((names(&old).len(), names(&new).len()), (2, 0));
        move_meetings(&old, &new, || Ok(())).unwrap();
        assert_eq!(names(&new), ["A", "B"]);
        assert!(new.join("B/Files/extra.txt").exists() && !old.exists());
    }

    #[test]
    fn refuses_folders_that_would_not_work() {
        let (_dir, old, new) = folders();
        assert!(check(&old, &old).is_err());
        assert!(check(&old, &old.join("A")).is_err());
        assert!(check(&old, Path::new("relative")).is_err());
        assert!(check(&old, &new.join("a/b")).is_ok());
        assert!(names(&new.join("a/b")).is_empty());
    }

    #[test]
    fn keeps_other_settings_and_comments() {
        let dir = tempfile::tempdir().unwrap();
        let config = dir.path().join("config.toml");
        save_setting(&config, Path::new("/one")).unwrap();
        assert_eq!(std::fs::read_to_string(&config).unwrap(), "notes_dir = \"/one\"\n");
        std::fs::write(&config, "# mine\nnotes_dir = \"/one\"\nnotes_model = \"opus\" # best\n")
            .unwrap();
        save_setting(&config, Path::new("/two \"x\"")).unwrap();
        let text = std::fs::read_to_string(&config).unwrap();
        assert!(text.starts_with("# mine\n") && text.ends_with("notes_model = \"opus\" # best\n"));
        assert_eq!(
            crate::config::Config::load(&config).unwrap().notes_dir,
            Path::new("/two \"x\"")
        );
    }
}
