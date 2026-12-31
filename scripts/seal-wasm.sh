#!/bin/sh
# Builds the seal crate for the browser into the web app, where the result is committed.
set -eu
cd "$(dirname "$0")/.."
out=web/resources/js/seal
version=$(grep -A1 '^name = "wasm-bindgen"$' Cargo.lock | sed -n 's/^version = "\(.*\)"$/\1/p')
if [ "$(wasm-bindgen --version 2>/dev/null)" != "wasm-bindgen $version" ]; then
  echo "Install the matching tool first: cargo install wasm-bindgen-cli --version $version --locked" >&2
  exit 1
fi
RUSTFLAGS='--cfg getrandom_backend="wasm_js"' \
  cargo build -p sift-seal --release --target wasm32-unknown-unknown
rm -rf "$out/pkg"
wasm-bindgen --target web --out-dir "$out/pkg" \
  target/wasm32-unknown-unknown/release/sift_seal.wasm
scripts/seal-lock.sh > "$out/seal.lock"
