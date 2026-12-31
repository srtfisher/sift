use argon2::{Algorithm, Argon2, Params, Version};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use serde::{Deserialize, Serialize};
use zeroize::{Zeroize, ZeroizeOnDrop, Zeroizing};

use crate::{
    Error,
    sealed::{aad, open, random, random_nonce, seal},
};

pub const MIN_PASSPHRASE_CHARS: usize = 12;

const WRAP_VERSION: u8 = 1;
const WRAP: &[u8] = b"sift/v1/wrap";
const SALT_LEN: usize = 16;
// A wrap comes from the server, so cap the work it can ask a device to do.
const MAX_MEM_KIB: u32 = 1024 * 1024;
const MAX_PASSES: u32 = 16;
const MAX_LANES: u32 = 8;

/// The key that seals everything in an account.
#[derive(Clone, Zeroize, ZeroizeOnDrop)]
pub struct MasterKey([u8; 32]);

/// The key for one public link. It only ever travels in the link itself.
#[derive(Clone, Zeroize, ZeroizeOnDrop)]
pub struct ShareKey([u8; 32]);

macro_rules! key_methods {
    ($name:ident) => {
        impl $name {
            pub fn generate() -> Self {
                Self(random())
            }

            pub fn from_bytes(bytes: &[u8]) -> Result<Self, Error> {
                bytes.try_into().map(Self).map_err(|_| Error::Malformed)
            }

            pub fn as_bytes(&self) -> &[u8; 32] {
                &self.0
            }
        }
    };
}
key_methods!(MasterKey);
key_methods!(ShareKey);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct KdfParams {
    pub mem_kib: u32,
    pub passes: u32,
    pub lanes: u32,
}

impl Default for KdfParams {
    fn default() -> Self {
        Self { mem_kib: 64 * 1024, passes: 3, lanes: 1 }
    }
}

/// A master key sealed under a passphrase. Safe to store on the server.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct KeyWrap {
    pub v: u8,
    pub generation: u32,
    pub kdf: KdfParams,
    pub salt: String,
    pub sealed: String,
}

pub fn wrap_master_key(
    key: &MasterKey,
    passphrase: &str,
    generation: u32,
) -> Result<KeyWrap, Error> {
    wrap_master_key_with(key, passphrase, generation, KdfParams::default())
}

pub fn wrap_master_key_with(
    key: &MasterKey,
    passphrase: &str,
    generation: u32,
    kdf: KdfParams,
) -> Result<KeyWrap, Error> {
    if passphrase.chars().count() < MIN_PASSPHRASE_CHARS {
        return Err(Error::PassphraseTooShort);
    }
    let salt: [u8; SALT_LEN] = random();
    let passphrase_key = derive(passphrase, &salt, kdf)?;
    let sealed = seal(&passphrase_key, &wrap_aad(generation), key.as_bytes(), &random_nonce());
    Ok(KeyWrap {
        v: WRAP_VERSION,
        generation,
        kdf,
        salt: URL_SAFE_NO_PAD.encode(salt),
        sealed: URL_SAFE_NO_PAD.encode(sealed),
    })
}

pub fn unwrap_master_key(wrap: &KeyWrap, passphrase: &str) -> Result<MasterKey, Error> {
    if wrap.v != WRAP_VERSION {
        return Err(Error::UnknownVersion(wrap.v));
    }
    let salt = URL_SAFE_NO_PAD.decode(&wrap.salt).map_err(|_| Error::Malformed)?;
    let sealed = URL_SAFE_NO_PAD.decode(&wrap.sealed).map_err(|_| Error::Malformed)?;
    let passphrase_key = derive(passphrase, &salt, wrap.kdf)?;
    let key = open(&passphrase_key, &wrap_aad(wrap.generation), &sealed).map_err(|e| match e {
        Error::Tampered => Error::WrongPassphrase,
        other => other,
    })?;
    MasterKey::from_bytes(&Zeroizing::new(key))
}

fn derive(passphrase: &str, salt: &[u8], kdf: KdfParams) -> Result<Zeroizing<[u8; 32]>, Error> {
    if salt.len() != SALT_LEN
        || kdf.mem_kib > MAX_MEM_KIB
        || kdf.passes > MAX_PASSES
        || kdf.lanes > MAX_LANES
    {
        return Err(Error::Malformed);
    }
    let params =
        Params::new(kdf.mem_kib, kdf.passes, kdf.lanes, Some(32)).map_err(|_| Error::Malformed)?;
    let mut out = Zeroizing::new([0; 32]);
    Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
        .hash_password_into(passphrase.as_bytes(), salt, out.as_mut())
        .map_err(|_| Error::Malformed)?;
    Ok(out)
}

fn wrap_aad(generation: u32) -> Vec<u8> {
    let mut out = aad(WRAP, &[]);
    out.extend_from_slice(&generation.to_be_bytes());
    out
}
