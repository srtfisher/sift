#!/bin/sh
# Signs dist/Sift.app, replacing any signature it has.
set -eu
cd "$(dirname "$0")/.."
app=dist/Sift.app
# A stable identity lets macOS remember Sift's permissions from one build to the next.
identity=${SIFT_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning |
    awk '/Apple Development|Developer ID Application/ { print $2; exit }')}
if [ -z "$identity" ]; then
    echo "No signing certificate found. macOS will ask for permissions again after every build." >&2
    identity=-
fi
# The hardened runtime only loads frameworks from the same team, and an unsigned build has none.
runtime="--options runtime"
if [ "$identity" = - ]; then runtime=; fi
sparkle=$app/Contents/Frameworks/Sparkle.framework
# Signing the app seals what is inside it, so this goes first.
for part in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle"; do
    codesign --force $runtime --sign "$identity" "$part"
done
codesign --force $runtime --identifier com.srtfisher.sift.mcp \
    --sign "$identity" "$app/Contents/MacOS/sift-mcp"
codesign --force $runtime --entitlements app/Resources/Sift.entitlements \
    --sign "$identity" "$app"
