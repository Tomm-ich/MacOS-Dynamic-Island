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
# On a busy Mac, such as a runner of GitHub, hdiutil now and then says "Resource busy". Then a second try works.
for try in 1 2 3 4 5; do
  if SAYS="$(hdiutil create -volname Eiland -srcfolder "$STAGE" -format UDZO -ov dist/Eiland.dmg 2>&1)"; then break; fi
  echo "Attempt $try to make Eiland.dmg failed: $SAYS" >&2
  [[ $try -lt 5 ]] || exit 1
  sleep $((try * 3))
done
hdiutil verify -quiet dist/Eiland.dmg
ls -lh dist/Eiland.dmg dist/Eiland.zip
