use std::path::Path;

#[derive(Debug, thiserror::Error, uniffi::Error)]
#[uniffi(flat_error)]
pub enum SiftError {
    #[error("{0}")]
    Files(String),
    #[error("{0}")]
    Config(String),
    #[error("{0}")]
    Claude(String),
    #[error("{0}")]
    Meeting(String),
    #[error(
        "The notes changed on disk while Claude was working, so nothing was replaced. Try again."
    )]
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

/// Replaces a file in one step, so a crash never leaves half of it.
pub fn write_atomically(path: &Path, contents: &str) -> Result<()> {
    let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("file");
    let temporary = path.with_file_name(format!(".{name}.tmp"));
    std::fs::write(&temporary, contents).at("write", &temporary)?;
    std::fs::rename(&temporary, path).at("write", path)
}
