#!/bin/sh
# Fails when the committed browser build is older than the seal crate's source.
set -eu
cd "$(dirname "$0")/.."
lock=web/resources/js/seal/seal.lock
if [ ! -f "$lock" ] || [ "$(cat "$lock")" != "$(scripts/seal-lock.sh)" ]; then
  echo "The browser build of seal is out of date. Run scripts/build-seal-wasm.sh and commit the result." >&2
  exit 1
fi
