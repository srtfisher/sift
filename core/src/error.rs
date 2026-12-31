use std::io::Write;
use std::path::Path;

#[derive(Debug, thiserror::Error, uniffi::Error)]
#[uniffi(flat_error)]
pub enum SiftError {
    #[error("{0}")]
    Files(String),
    #[error("{0}")]
    Config(String),
    #[error("{0}")]
    Assistant(String),
    #[error("{0}")]
    Meeting(String),
    #[error("{0}")]
    Sync(String),
    #[error("The notes changed on disk in the meantime, so nothing was replaced. Try again.")]
    Conflict,
}

pub type Result<T> = std::result::Result<T, SiftError>;

/// A panic while a lock was held must not make every later call panic too.
pub trait Held<G> {
    fn held(self) -> G;
}

impl<G> Held<G> for std::sync::LockResult<G> {
    fn held(self) -> G {
        self.unwrap_or_else(std::sync::PoisonError::into_inner)
    }
}

pub trait PathContext<T> {
    fn at(self, action: &str, path: &Path) -> Result<T>;
}

impl<T> PathContext<T> for std::io::Result<T> {
    fn at(self, action: &str, path: &Path) -> Result<T> {
        self.map_err(|e| SiftError::Files(format!("Could not {action} {}: {e}", path.display())))
    }
}

/// Replaces a file in one step, so a crash never leaves half of it. Keeps who may read it.
pub fn write_atomically(path: &Path, contents: &str) -> Result<()> {
    let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("file");
    let temporary = path.with_file_name(format!(".{name}.tmp"));
    std::fs::File::create(&temporary)
        .and_then(|mut file| {
            if let Ok(old) = std::fs::metadata(path) {
                file.set_permissions(old.permissions())?;
            }
            file.write_all(contents.as_bytes())
        })
        .at("write", &temporary)?;
    std::fs::rename(&temporary, path).at("write", path)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Arc, Mutex};

    #[test]
    fn a_lock_still_works_after_a_panic_while_it_was_held() {
        let lock = Arc::new(Mutex::new(1));
        let held = lock.clone();
        let _ = std::thread::spawn(move || {
            let _guard = held.lock().unwrap();
            panic!("on purpose");
        })
        .join();
        assert!(lock.is_poisoned());
        assert_eq!(*lock.lock().held(), 1);
    }
}
