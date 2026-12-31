#!/bin/sh
# End to end: the Rust core signs in and syncs to a running copy of the web app,
# then the browser's code opens what arrived and compares it with what the Mac had.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
port=${SIFT_E2E_PORT:-8765}
server="http://127.0.0.1:$port"
trap 'kill "$pid" 2>/dev/null || true; rm -rf "$work"' EXIT

cd "$root/web"
[ -f .env ] || { cp .env.example .env && php artisan key:generate --quiet; }
export APP_ENV=testing APP_URL="$server" DB_CONNECTION=sqlite DB_DATABASE="$work/e2e.sqlite"
export MAIL_MAILER=array SESSION_DRIVER=array CACHE_STORE=array SIFT_SIGNUPS=open
touch "$DB_DATABASE"
php artisan migrate --force --quiet
# PHP's own server, started directly so that stopping it leaves nothing behind.
(cd public && exec php -S "127.0.0.1:$port" ../vendor/laravel/framework/src/Illuminate/Foundation/resources/server.php) >"$work/server.log" 2>&1 &
pid=$!
for _ in $(seq 1 50); do
  if php -r "exit(@fsockopen('127.0.0.1', $port) ? 0 : 1);"; then break; fi
  sleep 0.2
done

cd "$root"
SIFT_E2E_SERVER="$server" SIFT_E2E_WEB="$root/web" SIFT_E2E_OUT="$work/expected.json" \
  cargo test -p sift-core --test e2e_sync -- --ignored --nocapture

cd "$root/web"
token=$(php artisan sift:token priya@example.com --name="Browser check" | tail -1)
SIFT_E2E_SERVER="$server" SIFT_E2E_TOKEN="$token" SIFT_E2E_OUT="$work/expected.json" \
  npx vitest run --config vitest.e2e.config.ts
