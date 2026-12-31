# Sift on the web

The optional web companion for Sift: a place to read, export and share the notes a Mac has synced. Everything it stores is sealed on the Mac first, so the server cannot read it. The design is in [docs/web-sync.md](../docs/web-sync.md).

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

## Check it

```sh
composer lint   # formatting and static analysis
composer test   # PHP tests
npm run types   # TypeScript
npm test        # browser-side tests
```

## The encryption module

`resources/js/seal/pkg` is the `seal` crate built for the browser. It is committed so that hosting needs no Rust toolchain. After changing anything under `seal/`, run `scripts/build-seal-wasm.sh` from the repository root and commit the result. CI fails if it is out of date.
