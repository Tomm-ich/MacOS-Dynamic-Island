#!/bin/bash
# Makes the two downloads of a release: dist/Eiland.dmg to drag from, dist/Eiland.zip for Terminal.
set -euo pipefail
cd "$(dirname "$0")/.."
EILAND_ARCHS="arm64 x86_64" ./scripts/build-app.sh
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
rm -f dist/Eiland.dmg dist/Eiland.zip
ditto -c -k --keepParent dist/Eiland.app dist/Eiland.zip
ditto dist/Eiland.app "$STAGE/Eiland.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname Eiland -srcfolder "$STAGE" -format UDZO -ov dist/Eiland.dmg
hdiutil verify -quiet dist/Eiland.dmg
ls -lh dist/Eiland.dmg dist/Eiland.zip
