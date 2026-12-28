#!/bin/sh
# Prints what CHANGELOG.md says about a version, and about earlier ones up to a total of COUNT.
# Usage: release-notes.sh VERSION [COUNT]
set -eu
cd "$(dirname "$0")/.."
notes=$(awk -v version="$1" -v count="${2:-1}" '
    /^## / {
        if ($2 == version) found = 1
        if (found && ++sections > count) exit
        if (count == 1) next
    }
    found
' CHANGELOG.md)
if [ -z "$(printf %s "$notes" | grep -v '^## ')" ]; then
    echo "CHANGELOG.md says nothing about $1. Describe what changed under \"## $1\", then release it." >&2
    exit 1
fi
# Command substitution drops the blank lines at the end, and sed the ones at the start.
printf '%s\n' "$notes" | sed '/./,$!d'
