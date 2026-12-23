#!/bin/sh
# Packs dist/Sift.app, built by build-app.sh, into dist/Sift.dmg.
set -eu
cd "$(dirname "$0")/.."
staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
ditto dist/Sift.app "$staging/Sift.app"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -ov -volname Sift -srcfolder "$staging" -format UDZO dist/Sift.dmg
echo "Built dist/Sift.dmg"
