#!/bin/sh
# Builds dist/Sift.app. With --install, also replaces the copy in /Applications and opens it.
set -eu
cd "$(dirname "$0")/.."
scripts/build-core.sh
target=aarch64-apple-darwin
cargo build --quiet --release -p sift-mcp --target $target
# Without --disable-keychain, a build can hang on a keychain prompt while fetching packages.
swift build --package-path app --configuration release --disable-keychain
products=$(swift build --package-path app --configuration release --disable-keychain --show-bin-path)

app=dist/Sift.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/Sift" "target/$target/release/sift-mcp" "$app/Contents/MacOS/"
cp app/Resources/Info.plist "$app/Contents/"
if [ -n "${SIFT_VERSION:-}" ]; then
    plutil -replace CFBundleShortVersionString -string "$SIFT_VERSION" "$app/Contents/Info.plist"
fi
if [ -n "${SIFT_BUILD:-}" ]; then
    plutil -replace CFBundleVersion -string "$SIFT_BUILD" "$app/Contents/Info.plist"
fi
if [ -n "${SIFT_COMMIT:-}" ]; then
    plutil -insert SiftCommit -string "$SIFT_COMMIT" "$app/Contents/Info.plist"
fi
cp app/Resources/AppIcon.icns "$app/Contents/Resources/"
cp -R app/Resources/Fonts "$app/Contents/Resources/"
cp -R raycast "$app/Contents/Resources/"
find "$products" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$app/Contents/Resources/" \;

# A stable identity lets macOS remember Sift's permissions from one build to the next.
identity=${SIFT_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning |
    awk '/Apple Development|Developer ID Application/ { print $2; exit }')}
if [ -z "$identity" ]; then
    echo "No signing certificate found. macOS will ask for permissions again after every build." >&2
    identity=-
fi
# Signing the app seals what is inside it, so this goes first.
codesign --force --options runtime --identifier com.srtfisher.sift.mcp \
    --sign "$identity" "$app/Contents/MacOS/sift-mcp"
codesign --force --options runtime --entitlements app/Resources/Sift.entitlements \
    --sign "$identity" "$app"
echo "Built $app"

if [ "${1:-}" = "--install" ]; then
    osascript -e 'if application id "com.srtfisher.sift" is running then tell application id "com.srtfisher.sift" to quit' || true
    rm -rf /Applications/Sift.app
    ditto "$app" /Applications/Sift.app
    open /Applications/Sift.app
fi
