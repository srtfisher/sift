#!/bin/sh
# Redraws app/Resources/AppIcon.icns from the logo in SiftMark.swift.
set -eu
cd "$(dirname "$0")/.."
tool=$(mktemp -d)/make-icon
swiftc -parse-as-library scripts/make-icon.swift app/Sources/Sift/SiftMark.swift -o "$tool"
"$tool" app/Resources/AppIcon.icns
