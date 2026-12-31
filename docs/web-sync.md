# Web sync design

This is the design for Sift's optional web companion: a place to read, export and share the notes your Mac has synced. It describes what is being built and why. Nothing here is required to use Sift. Without an account the Mac app works exactly as it does today, offline, with notes as Markdown files in a folder you pick.

## Goals

- Sync is opt-in. No account, no network calls to Sift's server, until you turn it on.
- Synced notes are end-to-end encrypted, always. The server stores sealed data and cannot read titles, dates, attendees, tags, notes or transcripts. The one exception is a copy you choose to share with a public link.
- On the web you can sign in, read notes and transcripts, export Markdown, create and revoke public links, and delete everything.
- The Mac stays the source of truth. The audio never leaves it.
- One person can run and maintain the service.

## Non-goals for the first version

- Editing on the web. The web is read-only, so there is no merge logic.
- Syncing between two Macs. A second Mac can push its own meetings to the same account, but nothing is pulled down to a Mac.
- Server-side search. The browser searches after decrypting.
- Teams, shared libraries or comments.

## What must never happen

- A change in the notes folder (moved, renamed, unmounted, pointed somewhere else) deletes anything on the web.
- The server, its logs or its error reports hold readable note content (other than a copy shared with a public link), a passphrase or an unsealed key.
- Turning sync off or deleting the account touches the files on the Mac.

## Parts

| Part | Where | What it does |
| --- | --- | --- |
| `seal` crate | `seal/` | All encryption. Used by the Rust core and compiled to WebAssembly for the browser, so both run the same code |
| Web app | `web/` | Laravel. Accounts, the sync API, the encrypted store, and the React pages served through Inertia |
| Core sync | `core/src/sync/` | Decides what to push, seals it, and talks to the API |
| Mac app | `app/` | Sign-in through the browser, the Keychain, a Sync section in Settings, and when to run a sync |
| Marketing pages | `site/` | The homepage and changelog. The web app serves them, so the homepage stays at `/` |

Everything is on one domain. The homepage stays at `/`, sign-in is at `/login`, and the library is at `/notes`. The marketing pages run no script that reads account data, and the session cookie cannot be read by scripts at all.

Until hosting moves, the marketing pages keep deploying to Cloudflare from `site/` as they do today. The web app serves a copy of the same files, and CI fails if the copy is out of date.

## Encryption

### Keys

- **Master key.** 32 random bytes, made on the device that first turns sync on. It encrypts everything in the account.
- **Passphrase key.** Derived from the passphrase with Argon2id (64 MiB, 3 passes, 1 lane) and a random 16-byte salt. It does one job: sealing the master key.
- **Key wrap.** The master key sealed under the passphrase key. The server stores it along with the salt and the Argon2 settings. Key wraps live in their own table and carry a version number, so new kinds of wrap can be added later.

The passphrase is at least 4 characters, and Sift shows how strong it is as you type. A short one is your choice to make, but it is the only thing between a leaked copy of the server's data and your notes, so longer is safer. It never leaves the device it is typed on.

### Sealing

Everything is sealed with XChaCha20-Poly1305 and a random 24-byte nonce. The choice matches libsodium, which PHP ships with, so the server could open data it has been given a key for (see the MCP phase) without new code.

Items are sealed with a subkey made from the master key through HKDF-SHA-256 (`sift/v1/item`). The sealed bytes start with a one-byte format version.

The associated data binds each sealed item to its place: account ID, meeting ID, part name. The server cannot swap one meeting's notes for another's without the browser noticing. Rolling an item back to an older version is not detected in this version; the Mac is the source of truth and would overwrite it on the next sync.

### Passphrases

- **Unlocking in a browser.** The browser fetches the key wrap, derives the passphrase key, and opens the master key. A wrong passphrase fails to open it. The master key stays in memory. "Stay unlocked on this device" is an opt-in that keeps it in IndexedDB, sealed by a WebCrypto key the page cannot export.
- **Changing it.** The device re-seals the master key under the new passphrase and replaces the key wrap. No notes are re-uploaded.
- **Forgetting it.** Nobody can reset it from the web, and the server cannot help. A Mac that is already signed in holds the master key in its Keychain and can set a new passphrase from Settings. Without such a Mac, the fix is to delete the web copy and sync again under a new passphrase. The notes on the Mac are never at risk.
- **Replacing the master key.** In the first version this is "delete everything, then sync again": the Mac makes a new master key and pushes its notes under it. Public links are gone with the old data. Every key wrap and sealed part records a key generation number, so a later version can replace the key in place without changing the format. A Mac holding an older generation than the server's stops pushing and asks for the passphrase again.

### What this protects against, and what it does not

| Situation | Result |
| --- | --- |
| The database or a backup leaks | Sealed data, email addresses, sizes and timestamps. No content, except copies shared with a public link |
| Someone takes over your email | They can sign in and see sealed data. They can delete the account. They cannot read anything without the passphrase |
| Someone has a public link | They can read that one shared copy until it is revoked |
| The server is compromised and serves changed JavaScript | It could capture a passphrase typed into the browser. This is the limit of any web app that decrypts in the page. A strict content security policy, no third-party scripts and open source code reduce the risk but do not remove it |
| The server operator looks at what it can see | Your email, the name of each Mac that syncs and each AI app you connected, how many meetings you have, how big each part is, and when it changed |

## What is synced

Each meeting is pushed as up to four sealed parts.

| Part | Contents |
| --- | --- |
| `meta` | Title, start time, duration, app, attendees with corrected names, location, tags, whether action items are open, a short snippet |
| `notes` | The body of `Notes.md` |
| `transcript` | The body of `Transcript.md` |
| `my-notes` | The body of `My Notes.md`, when it exists |

`meta` is small, so the web library loads every meeting's `meta` in one request and opens the larger parts only when you open a meeting.

Not synced: audio, working files, templates, settings, the names file, undo history, and conflict copies.

Two small changes to the files on disk:

- **`sync_id`.** A random UUID written into the front matter of `Notes.md` the first time a meeting is synced. The existing `id` is a start time and can collide between Macs. If two folders carry the same `sync_id` (a copy made in Finder), the one Sift has not synced before gets a new one.
- **`minutes`.** How long the call was, which Sift already writes into the front matter when a meeting ends. Older meetings have none, and Sift estimates it from the transcript.

## Sync

### State on the Mac

`sync.json` in Sift's Application Support folder records the server address (Sift's own unless changed), the account email, whether sync is on, and for each synced meeting: its `sync_id`, a SHA-256 of each part as last pushed, and the server's version of each part. It is a separate file because `config.toml` rejects unknown keys, and an older Sift or `sift-mcp` reading a new key would fail.

The access token and the master key are in the Keychain. Swift reads them and passes them to the core for each sync.

### When it runs

- When a meeting finishes and its notes are written.
- After notes or tags are saved in Sift.
- When the notes folder changes on disk, after a short quiet period.
- At launch, and when the Mac comes back online.

Each run scans the notes folder, hashes each part, and pushes only parts whose hash differs from the last push. A failed run changes nothing in `sync.json` and is retried later. Sync never writes to a note other than adding `sync_id`.

### API

JSON over HTTPS under `/api/v1`, with a bearer token per device.

| Request | Purpose |
| --- | --- |
| `GET /key` | The key wrap for this account |
| `PUT /key` | Set or replace the key wrap |
| `GET /items` | Every part's meeting ID, part name, version and key generation, plus tombstones |
| `GET /items/{meeting}/{part}` | One sealed part |
| `PUT /items/{meeting}/{part}` | Store a sealed part. `If-Match` carries the version the device last saw, or `*` for a new part. The server answers with the new version |
| `DELETE /items/{meeting}` | Delete a meeting's parts and leave a tombstone |
| `DELETE /account` | Delete everything |

A part is at most 2 MB sealed. An account is capped at 500 MB. Requests are rate limited per account. When the server says it is busy, the Mac stops and tries again later.

If `If-Match` does not match, another Mac pushed first. The device fetches the current version number and pushes again: the last Mac to save wins. That is acceptable while the web cannot edit and Macs do not pull.

### Deleting

| What happens on the Mac | What happens on the web |
| --- | --- |
| A meeting is moved to the Trash in Sift | It is deleted from the web |
| The move is undone | It is pushed again |
| A synced meeting's folder is gone and Sift did not remove it | Nothing. Settings lists these meetings and offers "Remove from web" for each |
| The notes folder is missing or changed | Nothing. Sync pauses and says why |
| Sync is turned off | Nothing more is pushed. What is on the web stays until you delete it |

"Delete Immediately" in Sift counts the same as moving to the Trash.

A tombstone holds the meeting ID, a version and the time, nothing else. It stops a second Mac with a stale copy from bringing a deleted meeting back: a push to a deleted meeting is refused unless it names the tombstone's version. The Mac that deleted the meeting knows that version, so undoing the move, or putting the folder back from the Trash in Finder, pushes it again. Any other Mac that still has the folder lists it in Settings with "Sync again", which is a deliberate choice to bring it back.

Deleting a meeting from the web also deletes its public links. Undoing the delete does not bring the links back.

### Signing in from the Mac

1. Settings opens the browser to the web app with a device name and a one-time challenge.
2. You sign in there by email link and approve the device.
3. The web app returns to Sift through the `sift://` link with a one-time code.
4. Sift exchanges the code and the secret behind the challenge for a device token. Another app that grabbed the `sift://` link could not complete the exchange.
5. Sift asks for the passphrase: a new one if the account has no key yet, the existing one otherwise.

Devices are listed on the web and in Settings, and each can be signed out on its own.

## Accounts

- Sign-in is by a one-time email link that expires after 15 minutes, or by a passkey added in settings. There is no account password, so the passphrase is the only secret to remember and the two cannot be confused. Signing in, by either route, never unlocks the notes; that still takes the passphrase.
- Asking for a link with a new address creates the account when the link is used. Who may do that is a setting: anyone, anyone who knows the server's access token, or nobody. Existing accounts and an allowlist can always sign in. Requests for links are rate limited by address and by network.
- Sessions are cookie-based, same-site, secure and HTTP-only.
- "Delete everything" removes the account, every sealed part, the key wrap, public links, device tokens and sessions at once. There is no grace period. Backups age out on the host's schedule, and hold only sealed data.

## Hosting your own

The web app is the same code whether Sift runs it or you do, and the Mac app can sync with either: the server address is a setting, chosen before signing in.

A server is private unless told otherwise. By default it has no marketing pages (`/` goes to sign-in), is never indexed, and creates an account only for someone who gives the access token set by whoever runs it. Sift's own deployment turns the marketing pages on and opens sign-up. Because everything is sealed on the Mac, the person running a server cannot read the notes on it either, apart from copies shared with a public link.

## Public links

1. In the browser, with the library unlocked, you choose a meeting and which sections to include. The default is the title, date, summary and decisions. Action items and other people's items are a separate choice. The transcript, attendee list and tags are never included.
2. The browser builds that copy from the notes and uploads it unsealed. The server records which meeting ID the link belongs to, so it can remove the link when the meeting is deleted.
3. The link is `/s/{id}`, where the ID is 16 random bytes. Whoever has the link can read the copy. Nobody can guess one.
4. Revoking deletes the copy. The link stops working at once. Copies people already saved are theirs.

A shared copy is a snapshot. It does not change when the notes change; you can replace it from the share panel.

The public page tells other sites nothing about where a visitor came from, is not indexed (nor is any page but the marketing ones), and loads no third-party resources. Without JavaScript it shows the note as plain Markdown. Link previews can show the note's title.

AI agents can read a shared note without running the page. The same address answers `Accept: text/markdown` with the note as Markdown, following [acceptmarkdown.com](https://acceptmarkdown.com/): quality values are honored, a request for neither HTML nor Markdown gets a 406, and responses carry `Vary: Accept`. Adding `.md` to the address always gives Markdown, for tools that cannot set headers. The page advertises that address in a `Link` header and a `<link rel="alternate">`.

## Web app

- Laravel with Inertia and React in TypeScript. The pages follow the approved prototype: the blue list, the white reading pane, the Notes and Transcript switch, yellow tags, round action items, and the drifting small-talk bubbles on the sign-in page.
- Pages: sign in, unlock, library, meeting, share panel, export, settings (devices, passphrase, stay unlocked, delete everything), and the public page. A phone opens on the list and moves to a meeting through normal navigation.
- The server never renders synced notes. It sends sealed parts and the browser opens them. Only shared copies are readable on the server.
- Notes are Markdown, so the web renders Markdown and exports it unchanged. The transcript export is the transcript file as is.
- Search runs in the browser over the decrypted `meta` parts, and over notes it has already opened.
- Onboarding shows a made-up sample meeting bundled with the page, then explains that sync is turned on from the Mac and that a passphrase protects it.
- PostgreSQL holds everything, sealed parts included. A heavy user makes tens of megabytes a year, so object storage is not needed.
- The built WebAssembly module is committed, and CI fails if it is out of date, the same way the changelog page is checked. The host then needs no Rust toolchain.

## AI apps over MCP

Sift already has a local MCP server on the Mac, and that stays the private way to use notes with Claude or ChatGPT. The web app also has a remote MCP server at `/mcp` for their web and mobile apps. It has to hand over readable notes, which everything above makes impossible on purpose, so it is a separate grant that is off until you make it:

- A server offers it only when whoever runs it has set a secret key for the purpose. That key lives in the server's environment, never the database, so a copy of the database alone still opens nothing.
- Each AI app is approved on its own consent page, and approving asks for the passphrase. The browser opens the master key and seals a copy to the server's public key. That copy is stored for that one app and that one account.
- The app then signs in with OAuth and can search meetings and read notes and transcripts. It cannot change anything. The server opens only what a request asks for and stores none of it.
- Disconnecting an app deletes its copy of the key and its tokens. Because that cannot prove the server forgot the key, replacing the master key is the complete revoke.
- The web settings and the Mac's Sync settings both show which apps are connected and when each last read your notes.

The consent page says it plainly: while an AI app is connected, Sift's server can read your notes in order to pass them on.

## Hosting and operations

- A managed Laravel host with managed PostgreSQL, and a transactional mail service for sign-in links. No queues, caches or object storage are required at the start.
- Backups are the host's database backups. They contain sealed data only.
- Application logs record request paths, status codes and device IDs. They never record request bodies.
- Setting up the host, pointing the domain at it and setting up the mail domain is done by the owner and is not part of the pull requests below.
- The Mac app's Sync section stays hidden behind a setting until the release that launches sync, so the work can merge in steps. The server address has a default and can be overridden in `sync.json` for development.
- CI gains a `web` job (format, static analysis, tests, front-end build, WebAssembly freshness) that runs on Linux and joins the required `tests` gate. Changes under `web/` do not trigger Mac builds.

## What the public copy says

Today the site, the README and the privacy page say Sift has no server. When sync ships they change together to say:

- Sift works without an account, and your notes are files on your Mac.
- Sync is there if you want it. Nothing is sent until you turn it on.
- What you sync is encrypted on your Mac with a passphrase only you know. Sift's server cannot read it.
- A public link shares only the sections you pick, in a copy that is not encrypted, and you can take it back.
- You can delete everything from the web at any time. The audio never leaves your Mac.

The privacy page's table gains a column for what is sent to Sift's server.

## Order of work

Each step is a small pull request that can be reviewed on its own.

1. This document.
2. The `seal` crate with fixed test vectors.
3. The WebAssembly build of `seal` and its freshness check.
4. The Laravel app skeleton in `web/` and its CI job.
5. Email-link sign-in, sessions and "delete everything".
6. The homepage served by the web app, and the private self-hosted mode.
7. The sync API: key wraps, sealed parts, tombstones, device tokens and the device approval flow.
8. The web library: unlock, list, meeting, transcript, search and export.
9. Public links.
10. Onboarding and settings.
11. Core: `sync_id`, sync state, the API client and the push logic.
12. Mac app: Keychain, sign-in, the Sync section in Settings, and the triggers.
13. An end-to-end test: the core syncs to a running web app, and the browser's code opens what arrived.
14. The public copy, shipped in the release that turns sync on.
15. Passkey sign-in.
16. The remote MCP server for AI apps.
17. Settings laid out as sections, on the Mac and on the web.
