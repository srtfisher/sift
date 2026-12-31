use sift_seal::{
    Error, ItemContext, KdfParams, KeyWrap, MasterKey, ShareKey, open_item, open_share,
    open_share_owner, seal_item, seal_share, seal_share_owner, unwrap_master_key, wrap_master_key,
    wrap_master_key_with,
};

const FAST: KdfParams = KdfParams { mem_kib: 64, passes: 1, lanes: 1 };
const PASSPHRASE: &str = "correct horse battery";

fn ctx() -> ItemContext<'static> {
    ItemContext { account: "acct-1", meeting: "meeting-1", part: "notes" }
}

#[test]
fn round_trips_an_item() {
    let key = MasterKey::generate();
    let sealed = seal_item(&key, &ctx(), b"The launch moves to Friday.");
    assert_eq!(sealed[0], 1);
    assert_eq!(sealed.len(), 1 + 24 + 27 + 16);
    assert_eq!(open_item(&key, &ctx(), &sealed).unwrap(), b"The launch moves to Friday.");
}

#[test]
fn sealing_twice_gives_different_bytes() {
    let key = MasterKey::generate();
    assert_ne!(seal_item(&key, &ctx(), b"same"), seal_item(&key, &ctx(), b"same"));
}

#[test]
fn open_fails_when_context_differs() {
    let key = MasterKey::generate();
    let sealed = seal_item(&key, &ctx(), b"notes");
    for other in [
        ItemContext { account: "acct-2", ..ctx() },
        ItemContext { meeting: "meeting-2", ..ctx() },
        ItemContext { part: "transcript", ..ctx() },
    ] {
        assert_eq!(open_item(&key, &other, &sealed), Err(Error::Tampered));
    }
}

#[test]
fn context_fields_cannot_be_shifted_into_each_other() {
    let key = MasterKey::generate();
    let sealed = seal_item(&key, &ItemContext { account: "a", meeting: "b\0c", part: "d" }, b"x");
    let shifted = ItemContext { account: "a\0b", meeting: "c", part: "d" };
    assert_eq!(open_item(&key, &shifted, &sealed), Err(Error::Tampered));
}

#[test]
fn open_fails_on_a_flipped_byte() {
    let key = MasterKey::generate();
    let mut sealed = seal_item(&key, &ctx(), b"notes");
    let last = sealed.len() - 1;
    sealed[last] ^= 1;
    assert_eq!(open_item(&key, &ctx(), &sealed), Err(Error::Tampered));
}

#[test]
fn open_fails_with_another_key() {
    let sealed = seal_item(&MasterKey::generate(), &ctx(), b"notes");
    assert_eq!(open_item(&MasterKey::generate(), &ctx(), &sealed), Err(Error::Tampered));
}

#[test]
fn open_rejects_unknown_version() {
    let key = MasterKey::generate();
    let mut sealed = seal_item(&key, &ctx(), b"notes");
    sealed[0] = 2;
    assert_eq!(open_item(&key, &ctx(), &sealed), Err(Error::UnknownVersion(2)));
}

#[test]
fn open_rejects_truncated_input() {
    let key = MasterKey::generate();
    assert_eq!(open_item(&key, &ctx(), &[]), Err(Error::Malformed));
    assert_eq!(open_item(&key, &ctx(), &[1; 40]), Err(Error::Malformed));
}

#[test]
fn wrap_then_unwrap_returns_the_key() {
    let key = MasterKey::generate();
    let wrap = wrap_master_key_with(&key, PASSPHRASE, 3, FAST).unwrap();
    assert_eq!((wrap.v, wrap.generation), (1, 3));
    assert_eq!(unwrap_master_key(&wrap, PASSPHRASE).unwrap().as_bytes(), key.as_bytes());
}

#[test]
fn a_wrap_survives_json() {
    let key = MasterKey::generate();
    let wrap = wrap_master_key_with(&key, PASSPHRASE, 1, FAST).unwrap();
    let json = serde_json::to_string(&wrap).unwrap();
    let back: KeyWrap = serde_json::from_str(&json).unwrap();
    assert_eq!(unwrap_master_key(&back, PASSPHRASE).unwrap().as_bytes(), key.as_bytes());
}

#[test]
fn unwrap_with_wrong_passphrase_fails() {
    let wrap = wrap_master_key_with(&MasterKey::generate(), PASSPHRASE, 1, FAST).unwrap();
    assert!(matches!(
        unwrap_master_key(&wrap, "correct horse battery!"),
        Err(Error::WrongPassphrase)
    ));
}

#[test]
fn unwrap_fails_when_the_generation_is_changed() {
    let mut wrap = wrap_master_key_with(&MasterKey::generate(), PASSPHRASE, 1, FAST).unwrap();
    wrap.generation = 2;
    assert!(matches!(unwrap_master_key(&wrap, PASSPHRASE), Err(Error::WrongPassphrase)));
}

#[test]
fn wrap_rejects_short_passphrase() {
    let key = MasterKey::generate();
    assert!(matches!(wrap_master_key_with(&key, "abc", 1, FAST), Err(Error::PassphraseTooShort)));
    assert!(wrap_master_key_with(&key, "abcd", 1, FAST).is_ok());
    assert!(
        wrap_master_key_with(&key, "éééé", 1, FAST).is_ok(),
        "characters are counted, not bytes"
    );
    assert!(matches!(wrap_master_key_with(&key, "ééé", 1, FAST), Err(Error::PassphraseTooShort)));
}

#[test]
fn unwrap_rejects_unknown_version() {
    let mut wrap = wrap_master_key_with(&MasterKey::generate(), PASSPHRASE, 1, FAST).unwrap();
    wrap.v = 9;
    assert!(matches!(unwrap_master_key(&wrap, PASSPHRASE), Err(Error::UnknownVersion(9))));
}

#[test]
fn unwrap_rejects_absurd_kdf_settings() {
    let mut wrap = wrap_master_key_with(&MasterKey::generate(), PASSPHRASE, 1, FAST).unwrap();
    wrap.kdf.mem_kib = 8 * 1024 * 1024;
    assert!(matches!(unwrap_master_key(&wrap, PASSPHRASE), Err(Error::Malformed)));
}

#[test]
fn default_params_are_64_mib_3_1() {
    let kdf = KdfParams::default();
    assert_eq!((kdf.mem_kib, kdf.passes, kdf.lanes), (65536, 3, 1));
    let key = MasterKey::generate();
    let wrap = wrap_master_key(&key, PASSPHRASE, 1).unwrap();
    assert_eq!(wrap.kdf, kdf);
    assert_eq!(unwrap_master_key(&wrap, PASSPHRASE).unwrap().as_bytes(), key.as_bytes());
}

#[test]
fn share_round_trip_and_wrong_id_fails() {
    let key = ShareKey::generate();
    let sealed = seal_share(&key, "share-1", b"shared copy");
    assert_eq!(open_share(&key, "share-1", &sealed).unwrap(), b"shared copy");
    assert_eq!(open_share(&key, "share-2", &sealed), Err(Error::Tampered));
    assert_eq!(open_share(&ShareKey::generate(), "share-1", &sealed), Err(Error::Tampered));
}

#[test]
fn share_owner_round_trip_is_separate_from_items() {
    let key = MasterKey::generate();
    let sealed = seal_share_owner(&key, "acct-1", "share-1", b"{}");
    assert_eq!(open_share_owner(&key, "acct-1", "share-1", &sealed).unwrap(), b"{}");
    assert_eq!(open_share_owner(&key, "acct-2", "share-1", &sealed), Err(Error::Tampered));
    let as_item = ItemContext { account: "acct-1", meeting: "share-1", part: "" };
    assert_eq!(open_item(&key, &as_item, &sealed), Err(Error::Tampered));
}

#[test]
fn keys_must_be_32_bytes() {
    assert!(matches!(MasterKey::from_bytes(&[0; 31]), Err(Error::Malformed)));
    assert!(MasterKey::from_bytes(&[0; 32]).is_ok());
    assert!(matches!(ShareKey::from_bytes(&[0; 33]), Err(Error::Malformed)));
}

#[test]
fn only_the_server_key_opens_what_is_sealed_for_the_server() {
    let secret = [3u8; 32];
    let public = sift_seal::server_public_key(&secret).unwrap();
    let key = MasterKey::generate();

    let sealed = sift_seal::seal_for_server(&public, key.as_bytes()).unwrap();

    assert_eq!(sealed.len(), 32 + 16 + 32);
    assert_ne!(sealed, sift_seal::seal_for_server(&public, key.as_bytes()).unwrap());
    assert_eq!(sift_seal::open_as_server(&secret, &sealed).unwrap(), key.as_bytes());
    assert_eq!(sift_seal::open_as_server(&[4u8; 32], &sealed), Err(Error::Tampered));
    assert_eq!(sift_seal::seal_for_server(&[0u8; 31], b"x"), Err(Error::Malformed));
}
