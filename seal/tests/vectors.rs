//! Fixed inputs and outputs that the browser build is also checked against.

use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD as B64};
use serde::{Deserialize, Serialize};
use sift_seal::{
    ItemContext, KdfParams, KeyWrap, MasterKey, ShareKey, open_item, open_share,
    seal_item_with_nonce, seal_share_with_nonce, unwrap_master_key, wrap_master_key_with,
};

const PATH: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/tests/vectors.json");

#[derive(Serialize, Deserialize)]
struct Vectors {
    master_key: String,
    items: Vec<Item>,
    share: Share,
    wrap: Wrap,
    server: Server,
}

#[derive(Serialize, Deserialize)]
struct Server {
    secret_key: String,
    public_key: String,
    plaintext: String,
    sealed: String,
}

#[derive(Serialize, Deserialize)]
struct Item {
    account: String,
    meeting: String,
    part: String,
    nonce: String,
    plaintext: String,
    sealed: String,
}

#[derive(Serialize, Deserialize)]
struct Share {
    key: String,
    id: String,
    nonce: String,
    plaintext: String,
    sealed: String,
}

#[derive(Serialize, Deserialize)]
struct Wrap {
    passphrase: String,
    wrap: KeyWrap,
}

fn bytes(text: &str) -> Vec<u8> {
    B64.decode(text).unwrap()
}

#[test]
fn vectors_match() {
    let vectors: Vectors = serde_json::from_str(&std::fs::read_to_string(PATH).unwrap()).unwrap();
    let key = MasterKey::from_bytes(&bytes(&vectors.master_key)).unwrap();

    assert!(!vectors.items.is_empty());
    for item in &vectors.items {
        let ctx = ItemContext { account: &item.account, meeting: &item.meeting, part: &item.part };
        let sealed = bytes(&item.sealed);
        assert_eq!(open_item(&key, &ctx, &sealed).unwrap(), item.plaintext.as_bytes());
        let nonce = bytes(&item.nonce).try_into().unwrap();
        assert_eq!(seal_item_with_nonce(&key, &ctx, item.plaintext.as_bytes(), &nonce), sealed);
    }

    let share = &vectors.share;
    let share_key = ShareKey::from_bytes(&bytes(&share.key)).unwrap();
    let sealed = bytes(&share.sealed);
    assert_eq!(open_share(&share_key, &share.id, &sealed).unwrap(), share.plaintext.as_bytes());
    let nonce = bytes(&share.nonce).try_into().unwrap();
    assert_eq!(
        seal_share_with_nonce(&share_key, &share.id, share.plaintext.as_bytes(), &nonce),
        sealed
    );

    let server = &vectors.server;
    assert_eq!(
        sift_seal::open_as_server(&bytes(&server.secret_key), &bytes(&server.sealed)).unwrap(),
        bytes(&server.plaintext)
    );
    assert_eq!(
        sift_seal::server_public_key(&bytes(&server.secret_key)).unwrap().to_vec(),
        bytes(&server.public_key)
    );

    let opened = unwrap_master_key(&vectors.wrap.wrap, &vectors.wrap.passphrase).unwrap();
    assert_eq!(opened.as_bytes(), key.as_bytes());
}

#[test]
#[ignore = "rewrites vectors.json; run only when the format changes on purpose"]
fn write_vectors() {
    let key = MasterKey::from_bytes(&[7; 32]).unwrap();
    let account = "0190a3c2-0000-7000-8000-000000000001";
    let meeting = "5f0c1c5e-2f0b-4d5e-9b1a-000000000002";
    let parts = [
        ("meta", r#"{"title":"Northwind website launch","tags":["northwind"]}"#, 1u8),
        ("notes", "The launch moves to Friday.\n\n## Decisions\n\n- Launch on Friday\n", 2),
        ("transcript", "**Priya Shah** 0:08\nAre we still on for Friday?\n\n", 3),
        ("my-notes", "", 4),
    ];
    let items = parts
        .into_iter()
        .map(|(part, plaintext, n)| {
            let nonce = [n; 24];
            let ctx = ItemContext { account, meeting, part };
            Item {
                account: account.into(),
                meeting: meeting.into(),
                part: part.into(),
                nonce: B64.encode(nonce),
                plaintext: plaintext.into(),
                sealed: B64.encode(seal_item_with_nonce(&key, &ctx, plaintext.as_bytes(), &nonce)),
            }
        })
        .collect();

    let share_key = ShareKey::from_bytes(&[9; 32]).unwrap();
    let share_plaintext = r#"{"title":"Northwind website launch","markdown":"Launch on Friday."}"#;
    let share = Share {
        key: B64.encode(share_key.as_bytes()),
        id: "c2hhcmUtaWQtMDAwMDAwMQ".into(),
        nonce: B64.encode([5; 24]),
        plaintext: share_plaintext.into(),
        sealed: B64.encode(seal_share_with_nonce(
            &share_key,
            "c2hhcmUtaWQtMDAwMDAwMQ",
            share_plaintext.as_bytes(),
            &[5; 24],
        )),
    };

    let passphrase = "correct horse battery";
    let kdf = KdfParams { mem_kib: 64, passes: 1, lanes: 1 };
    let wrap = Wrap {
        passphrase: passphrase.into(),
        wrap: wrap_master_key_with(&key, passphrase, 1, kdf).unwrap(),
    };

    let secret = [11u8; 32];
    let public = sift_seal::server_public_key(&secret).unwrap();
    let server = Server {
        secret_key: B64.encode(secret),
        public_key: B64.encode(public),
        plaintext: B64.encode(key.as_bytes()),
        sealed: B64.encode(sift_seal::seal_for_server(&public, key.as_bytes()).unwrap()),
    };

    let vectors = Vectors { master_key: B64.encode(key.as_bytes()), items, share, wrap, server };
    std::fs::write(PATH, serde_json::to_string_pretty(&vectors).unwrap() + "\n").unwrap();
}
