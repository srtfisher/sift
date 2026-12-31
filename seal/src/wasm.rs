//! The same functions, exported for the browser.

use wasm_bindgen::prelude::*;

use crate::{Error, ItemContext, KeyWrap, MasterKey, ShareKey};

fn js(error: Error) -> JsError {
    JsError::new(&error.to_string())
}

fn master(key: &[u8]) -> Result<MasterKey, JsError> {
    MasterKey::from_bytes(key).map_err(js)
}

fn share(key: &[u8]) -> Result<ShareKey, JsError> {
    ShareKey::from_bytes(key).map_err(js)
}

#[wasm_bindgen(js_name = generateMasterKey)]
pub fn generate_master_key() -> Vec<u8> {
    MasterKey::generate().as_bytes().to_vec()
}

#[wasm_bindgen(js_name = generateShareKey)]
pub fn generate_share_key() -> Vec<u8> {
    ShareKey::generate().as_bytes().to_vec()
}

#[wasm_bindgen(js_name = wrapMasterKey)]
pub fn wrap_master_key(key: &[u8], passphrase: &str, generation: u32) -> Result<String, JsError> {
    let wrap = crate::wrap_master_key(&master(key)?, passphrase, generation).map_err(js)?;
    Ok(serde_json::to_string(&wrap).expect("a key wrap is plain data"))
}

#[wasm_bindgen(js_name = unwrapMasterKey)]
pub fn unwrap_master_key(wrap_json: &str, passphrase: &str) -> Result<Vec<u8>, JsError> {
    let wrap: KeyWrap = serde_json::from_str(wrap_json).map_err(|_| js(Error::Malformed))?;
    Ok(crate::unwrap_master_key(&wrap, passphrase).map_err(js)?.as_bytes().to_vec())
}

#[wasm_bindgen(js_name = sealItem)]
pub fn seal_item(
    key: &[u8],
    account: &str,
    meeting: &str,
    part: &str,
    data: &[u8],
) -> Result<Vec<u8>, JsError> {
    Ok(crate::seal_item(&master(key)?, &ItemContext { account, meeting, part }, data))
}

#[wasm_bindgen(js_name = openItem)]
pub fn open_item(
    key: &[u8],
    account: &str,
    meeting: &str,
    part: &str,
    sealed: &[u8],
) -> Result<Vec<u8>, JsError> {
    crate::open_item(&master(key)?, &ItemContext { account, meeting, part }, sealed).map_err(js)
}

#[wasm_bindgen(js_name = sealShare)]
pub fn seal_share(key: &[u8], share_id: &str, data: &[u8]) -> Result<Vec<u8>, JsError> {
    Ok(crate::seal_share(&share(key)?, share_id, data))
}

#[wasm_bindgen(js_name = openShare)]
pub fn open_share(key: &[u8], share_id: &str, sealed: &[u8]) -> Result<Vec<u8>, JsError> {
    crate::open_share(&share(key)?, share_id, sealed).map_err(js)
}

#[wasm_bindgen(js_name = sealShareOwner)]
pub fn seal_share_owner(
    key: &[u8],
    account: &str,
    share_id: &str,
    data: &[u8],
) -> Result<Vec<u8>, JsError> {
    Ok(crate::seal_share_owner(&master(key)?, account, share_id, data))
}

#[wasm_bindgen(js_name = openShareOwner)]
pub fn open_share_owner(
    key: &[u8],
    account: &str,
    share_id: &str,
    sealed: &[u8],
) -> Result<Vec<u8>, JsError> {
    crate::open_share_owner(&master(key)?, account, share_id, sealed).map_err(js)
}

#[wasm_bindgen(js_name = sealForServer)]
pub fn seal_for_server(public_key: &[u8], data: &[u8]) -> Result<Vec<u8>, JsError> {
    crate::seal_for_server(public_key, data).map_err(js)
}
