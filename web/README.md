# Sift on the web

The optional web companion for Sift: a place to read, export and share the notes a Mac has synced. Synced notes are sealed on the Mac first, so the server cannot read them. Only a copy shared with a public link is readable. The design is in [docs/web-sync.md](../docs/web-sync.md).

## Run it

Needs PHP 8.3 or newer, Composer and Node 22 or newer.

```sh
cd web
composer install
cp .env.example .env
php artisan key:generate
touch database/database.sqlite
php artisan migrate
npm ci
npm run dev        # in one terminal
php artisan serve  # in another
```

## Host your own

Sift on the Mac can sync to any server running this app: set the server address in Sift's Settings. A self-hosted server is private by default.

| Setting | Default | Meaning |
| --- | --- | --- |
| `SIFT_MARKETING` | `false` | Serve the Sift marketing pages at `/`. Leave off; `/` then goes to sign-in |
| `SIFT_SIGNUPS` | `token` | Who may create an account: `open`, `token` or `closed` |
| `SIFT_SIGNUP_TOKEN` | none | The access token a new account must give when `SIFT_SIGNUPS=token`. With none set, nobody new can sign up |
| `SIFT_ALLOWLIST` | none | Comma-separated addresses that can always sign in |
| `SIFT_AI_SECRET_KEY` | none | Lets accounts connect AI apps over MCP at `/mcp`. Base64 of 32 random bytes. Off while empty. Run `php artisan passport:keys` once as well |
| `TRUSTED_PROXIES` | none | The addresses of a load balancer or proxy in front of the app, or `*` |

Before going live, set `APP_ENV=production`, `APP_DEBUG=false` and `SESSION_SECURE_COOKIE=true`. The strict content security policy is only sent outside the `local` environment. If the app sits behind a load balancer or proxy, set `TRUSTED_PROXIES` to its addresses (or `*`), or rate limits will treat every visitor as one.

Existing accounts can always sign in. The server needs a database (SQLite works for one person, PostgreSQL otherwise) and a way to send mail for sign-in links. Synced notes are sealed on the Mac, so the person running the server can read only the copies shared with a public link.

## Check it

```sh
composer lint   # formatting and static analysis
composer test   # PHP tests
npm run types   # TypeScript
npm test        # browser-side tests
```

## The encryption module

`resources/js/seal/pkg` is the `seal` crate built for the browser. It is committed so that hosting needs no Rust toolchain. After changing anything under `seal/`, run `scripts/seal-wasm.sh` from the repository root and commit the result. CI fails if it is out of date.
