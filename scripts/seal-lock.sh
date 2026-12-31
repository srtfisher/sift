#!/bin/sh
# Prints a fingerprint of everything the browser build of the seal crate is made from.
set -eu
cd "$(dirname "$0")/.."
{
  grep -A1 '^name = "wasm-bindgen"$' Cargo.lock
  find seal/Cargo.toml seal/src -type f | LC_ALL=C sort | while read -r file; do
    echo "$file"
    cat "$file"
  done
} | shasum -a 256 | cut -d' ' -f1
