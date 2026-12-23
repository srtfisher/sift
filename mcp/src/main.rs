//! Lets AI apps read past meetings over the Model Context Protocol. It never changes anything.

mod server;

use rmcp::{ServiceExt, transport::stdio};
use std::path::PathBuf;

#[tokio::main(flavor = "current_thread")]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let service = server::Server::new(data_dir()?).serve(stdio()).await?;
    service.waiting().await?;
    Ok(())
}

/// The same folder the app uses. See `AppDelegate.dataFolder`.
fn data_dir() -> Result<PathBuf, &'static str> {
    if let Some(folder) = std::env::var_os("SIFT_DATA_DIR") {
        return Ok(folder.into());
    }
    let home = std::env::home_dir().ok_or("There is no home folder.")?;
    Ok(home.join("Library/Application Support/Sift"))
}
