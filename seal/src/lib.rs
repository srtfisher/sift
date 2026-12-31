//! Encryption for the notes Sift syncs. The Mac and the browser both run this code,
//! so what one seals the other can open.

mod keys;
mod sealed;
mod server;
#[cfg(target_arch = "wasm32")]
mod wasm;

pub use keys::{
    KdfParams, KeyWrap, MIN_PASSPHRASE_CHARS, MasterKey, ShareKey, unwrap_master_key,
    wrap_master_key, wrap_master_key_with,
};
pub use sealed::{
    ItemContext, open_item, open_share, open_share_owner, seal_item, seal_share, seal_share_owner,
};
#[doc(hidden)]
pub use sealed::{seal_item_with_nonce, seal_share_with_nonce};
pub use server::seal_for_server;
#[doc(hidden)]
pub use server::{open_as_server, server_public_key};

#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
pub enum Error {
    #[error("PassphraseTooShort")]
    PassphraseTooShort,
    #[error("WrongPassphrase")]
    WrongPassphrase,
    #[error("UnknownVersion")]
    UnknownVersion(u8),
    #[error("Malformed")]
    Malformed,
    #[error("Tampered")]
    Tampered,
}
