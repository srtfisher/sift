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
    #[error("The notes changed on disk in the meantime, so nothing was replaced. Try again.")]
    Conflict,
}

pub type Result<T> = std::result::Result<T, SiftError>;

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
