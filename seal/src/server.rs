//! Handing a copy of the master key to a server, for the one feature that needs the
//! server to read notes: an AI app the owner has connected. Only the server's secret
//! key opens what is sealed here.

use crypto_box::{
    PublicKey, SecretKey,
    aead::rand_core::{CryptoRng, Error as RngError, RngCore},
};

use crate::Error;

/// Seals data so that only the holder of the matching secret key can open it.
/// The format is libsodium's sealed box, which PHP opens natively.
pub fn seal_for_server(public_key: &[u8], data: &[u8]) -> Result<Vec<u8>, Error> {
    let key = PublicKey::from_slice(public_key).map_err(|_| Error::Malformed)?;
    key.seal(&mut SystemRng, data).map_err(|_| Error::Malformed)
}

#[doc(hidden)]
pub fn open_as_server(secret_key: &[u8], sealed: &[u8]) -> Result<Vec<u8>, Error> {
    let key = SecretKey::from_slice(secret_key).map_err(|_| Error::Malformed)?;
    key.unseal(sealed).map_err(|_| Error::Tampered)
}

#[doc(hidden)]
pub fn server_public_key(secret_key: &[u8]) -> Result<[u8; 32], Error> {
    let key = SecretKey::from_slice(secret_key).map_err(|_| Error::Malformed)?;
    Ok(key.public_key().to_bytes())
}

/// The system's random source, in the shape the sealed-box code asks for.
struct SystemRng;

impl RngCore for SystemRng {
    fn next_u32(&mut self) -> u32 {
        u32::from_le_bytes(crate::sealed::random())
    }

    fn next_u64(&mut self) -> u64 {
        u64::from_le_bytes(crate::sealed::random())
    }

    fn fill_bytes(&mut self, dest: &mut [u8]) {
        getrandom::fill(dest).expect("the system random source is unavailable");
    }

    fn try_fill_bytes(&mut self, dest: &mut [u8]) -> Result<(), RngError> {
        self.fill_bytes(dest);
        Ok(())
    }
}

impl CryptoRng for SystemRng {}
