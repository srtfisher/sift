#!/bin/sh
# Builds dist/Sift.app. With --install, also replaces the copy in /Applications and opens it.
set -eu
cd "$(dirname "$0")/.."
scripts/build-core.sh --release
target=aarch64-apple-darwin
cargo build --quiet --release -p sift-mcp --target $target &
server=$!
# Without --disable-keychain, a build can hang on a keychain prompt while fetching packages.
swift build --package-path app --configuration release --disable-keychain
products=$(swift build --package-path app --configuration release --disable-keychain --show-bin-path)
wait $server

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
    # Updates are found by build number, which only builds from GitHub have.
    plutil -insert SUFeedURL -string "https://github.com/srtfisher/sift/releases/latest/download/appcast.xml" \
        "$app/Contents/Info.plist"
fi
if [ -n "${SIFT_COMMIT:-}" ]; then
    plutil -insert SiftCommit -string "$SIFT_COMMIT" "$app/Contents/Info.plist"
fi
ditto "$products/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
# Only sandboxed apps need these.
rm -rf "$app/Contents/Frameworks/Sparkle.framework/XPCServices" \
    "$app/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices"
cp app/Resources/AppIcon.icns "$app/Contents/Resources/"
cp -R app/Resources/Fonts "$app/Contents/Resources/"
cp -R raycast "$app/Contents/Resources/"
find "$products" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$app/Contents/Resources/" \;

scripts/sign-app.sh
echo "Built $app"

if [ "${1:-}" = "--install" ]; then
    osascript -e 'if application id "com.srtfisher.sift" is running then tell application id "com.srtfisher.sift" to quit' || true
    rm -rf /Applications/Sift.app
    ditto "$app" /Applications/Sift.app
    open /Applications/Sift.app
fi
