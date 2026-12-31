use chacha20poly1305::{
    KeyInit, XChaCha20Poly1305, XNonce,
    aead::{Aead, Payload},
};
use hkdf::Hkdf;
use sha2::Sha256;
use zeroize::Zeroizing;

use crate::{Error, MasterKey, ShareKey};

pub(crate) const VERSION: u8 = 1;
pub(crate) const NONCE_LEN: usize = 24;
const TAG_LEN: usize = 16;

const ITEM: &[u8] = b"sift/v1/item";
const SHARE: &[u8] = b"sift/v1/share";
const SHARE_OWNER: &[u8] = b"sift/v1/share-owner";

/// Where a sealed part belongs. Opening fails if any of these differ from when it was sealed.
#[derive(Debug, Clone, Copy)]
pub struct ItemContext<'a> {
    pub account: &'a str,
    pub meeting: &'a str,
    pub part: &'a str,
}

pub fn seal_item(key: &MasterKey, ctx: &ItemContext, plaintext: &[u8]) -> Vec<u8> {
    seal_item_with_nonce(key, ctx, plaintext, &random_nonce())
}

pub fn seal_item_with_nonce(
    key: &MasterKey,
    ctx: &ItemContext,
    plaintext: &[u8],
    nonce: &[u8; NONCE_LEN],
) -> Vec<u8> {
    seal(&subkey(key, ITEM), &item_aad(ctx), plaintext, nonce)
}

pub fn open_item(key: &MasterKey, ctx: &ItemContext, sealed: &[u8]) -> Result<Vec<u8>, Error> {
    open(&subkey(key, ITEM), &item_aad(ctx), sealed)
}

pub fn seal_share(key: &ShareKey, share_id: &str, plaintext: &[u8]) -> Vec<u8> {
    seal_share_with_nonce(key, share_id, plaintext, &random_nonce())
}

pub fn seal_share_with_nonce(
    key: &ShareKey,
    share_id: &str,
    plaintext: &[u8],
    nonce: &[u8; NONCE_LEN],
) -> Vec<u8> {
    seal(key.as_bytes(), &aad(SHARE, &[share_id]), plaintext, nonce)
}

pub fn open_share(key: &ShareKey, share_id: &str, sealed: &[u8]) -> Result<Vec<u8>, Error> {
    open(key.as_bytes(), &aad(SHARE, &[share_id]), sealed)
}

pub fn seal_share_owner(
    key: &MasterKey,
    account: &str,
    share_id: &str,
    plaintext: &[u8],
) -> Vec<u8> {
    let aad = aad(SHARE_OWNER, &[account, share_id]);
    seal(&subkey(key, SHARE_OWNER), &aad, plaintext, &random_nonce())
}

pub fn open_share_owner(
    key: &MasterKey,
    account: &str,
    share_id: &str,
    sealed: &[u8],
) -> Result<Vec<u8>, Error> {
    open(&subkey(key, SHARE_OWNER), &aad(SHARE_OWNER, &[account, share_id]), sealed)
}

pub(crate) fn seal(
    key: &[u8; 32],
    aad: &[u8],
    plaintext: &[u8],
    nonce: &[u8; NONCE_LEN],
) -> Vec<u8> {
    let cipher = XChaCha20Poly1305::new(key.into());
    let body = cipher
        .encrypt(&XNonce::from(*nonce), Payload { msg: plaintext, aad })
        .expect("sealing only fails for inputs far larger than a note");
    let mut out = Vec::with_capacity(1 + NONCE_LEN + body.len());
    out.push(VERSION);
    out.extend_from_slice(nonce);
    out.extend_from_slice(&body);
    out
}

pub(crate) fn open(key: &[u8; 32], aad: &[u8], sealed: &[u8]) -> Result<Vec<u8>, Error> {
    let (&version, rest) = sealed.split_first().ok_or(Error::Malformed)?;
    if version != VERSION {
        return Err(Error::UnknownVersion(version));
    }
    if rest.len() < NONCE_LEN + TAG_LEN {
        return Err(Error::Malformed);
    }
    let (nonce, body) = rest.split_at(NONCE_LEN);
    let nonce: [u8; NONCE_LEN] = nonce.try_into().map_err(|_| Error::Malformed)?;
    XChaCha20Poly1305::new(key.into())
        .decrypt(&XNonce::from(nonce), Payload { msg: body, aad })
        .map_err(|_| Error::Tampered)
}

pub(crate) fn random_nonce() -> [u8; NONCE_LEN] {
    random()
}

pub(crate) fn random<const N: usize>() -> [u8; N] {
    let mut bytes = [0; N];
    getrandom::fill(&mut bytes).expect("the system random source is unavailable");
    bytes
}

fn subkey(key: &MasterKey, info: &[u8]) -> Zeroizing<[u8; 32]> {
    let mut out = Zeroizing::new([0; 32]);
    Hkdf::<Sha256>::new(None, key.as_bytes())
        .expand(info, out.as_mut())
        .expect("32 bytes is a valid HKDF output length");
    out
}

fn item_aad(ctx: &ItemContext) -> Vec<u8> {
    aad(ITEM, &[ctx.account, ctx.meeting, ctx.part])
}

// Each field carries its length so two different sets of fields never produce the same bytes.
pub(crate) fn aad(label: &[u8], fields: &[&str]) -> Vec<u8> {
    let mut out = label.to_vec();
    for field in fields {
        out.extend_from_slice(&(field.len() as u32).to_be_bytes());
        out.extend_from_slice(field.as_bytes());
    }
    out
}
