#!/bin/sh
# Builds the Rust core and its Swift bindings into app/, for tests or, with --release, for the app.
set -eu
cd "$(dirname "$0")/.."
target=aarch64-apple-darwin
profile=debug
if [ "${1:-}" = --release ]; then profile=release; fi
library=target/$target/$profile/libsift_core.a
generated=app/Sources/SiftCore/Generated
framework=app/Frameworks/SiftCoreFFI.xcframework
headers=target/headers

cargo build --quiet ${1:+"$1"} -p sift-core --target $target
cargo build --quiet -p bindgen
rm -rf "$generated" "$framework" "$headers"
mkdir -p "$generated" app/Frameworks "$headers"
target/debug/bindgen --swift-sources "$library" "$generated"
target/debug/bindgen --headers "$library" "$headers"
target/debug/bindgen --modulemap --module-name sift_coreFFI --modulemap-filename module.modulemap \
    "$library" "$headers"
xcodebuild -create-xcframework -library "$library" -headers "$headers" -output "$framework" >/dev/null
