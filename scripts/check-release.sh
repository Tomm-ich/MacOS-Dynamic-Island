#!/bin/bash
# check-release.sh <tag>: whether this can go out as that version. Installed copies only take an update with a higher
# version and a higher build number, and otherwise nobody would hear that something is wrong. Says what is, if anything.
set -euo pipefail
cd "$(dirname "$0")/.."
TAG="$1"
number() { git show "$1:scripts/build-app.sh" | sed -n 's/^BUILD=//p'; }
grep -Fqx "VERSION=${TAG#v}" scripts/build-app.sh || { echo "$TAG is not the VERSION in scripts/build-app.sh."; exit 1; }
if grep -q '@@' .github/release-notes.md; then echo "The release notes are not finished."; exit 1; fi
BEFORE="$(git describe --tags --abbrev=0 --match 'v*' "$TAG^")"
[ "$(number "$TAG")" -gt "$(number "$BEFORE")" ] || { echo "BUILD in scripts/build-app.sh has to be higher than $(number "$BEFORE"), that of $BEFORE."; exit 1; }
