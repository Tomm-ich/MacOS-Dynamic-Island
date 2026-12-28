#!/bin/bash
# Builds dist/Eiland.app for this Mac. EILAND_ARCHS="arm64 x86_64" makes one app for every Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=3.5
BUILD=11
# Names that exist only in someone's own network. Home Assistant has no certificate there, so for these macOS has to allow
# that. Anywhere else it stays forbidden. The same names are in HomeAssistantAddress.
AT_HOME="lan home internal home.arpa localdomain fritz.box ts.net"
# Sign outside Documents: iCloud adds file attributes there that codesign refuses.
STAGE="$(mktemp -d)"
KEYS="$STAGE/keys.keychain-db"
trap '[ ! -e "$KEYS" ] || security delete-keychain "$KEYS"; rm -rf "$STAGE"' EXIT
APP="$STAGE/Eiland.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
# One architecture at a time, and glued together below. Needs Xcode: the Command Line Tools lack what SwiftUI needs.
for ARCH in ${EILAND_ARCHS:-$(uname -m)}; do
  swift build -c release --arch "$ARCH"
  BIN="$(swift build -c release --arch "$ARCH" --show-bin-path)"
  mkdir "$STAGE/$ARCH"
  cp "$BIN/Eiland" "$BIN/EilandCLI" "$STAGE/$ARCH/"
done
lipo -create "$STAGE"/*/Eiland -output "$APP/Contents/MacOS/Eiland"
# In its own folder: 'Eiland' and 'eiland' are the same file name on a Mac.
lipo -create "$STAGE"/*/EilandCLI -output "$APP/Contents/Helpers/eiland"
# The debug symbols contain the folder names of whoever built it.
strip -S "$APP/Contents/MacOS/Eiland" "$APP/Contents/Helpers/eiland"
swift scripts/icon.swift "$STAGE/AppIcon.iconset"
iconutil -c icns "$STAGE/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>Eiland</string>
  <key>CFBundleIdentifier</key><string>local.eiland</string>
  <key>CFBundleExecutable</key><string>Eiland</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>nl</string></array>
  <key>LSMinimumSystemVersion</key><string>14.4</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 Tomm-ich. MIT License.</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>local.eiland.link</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>CFBundleURLSchemes</key><array><string>eiland</string></array>
  </dict></array>
  <key>NSAppleEventsUsageDescription</key><string>Eiland shows the artwork and controls the music and films you play.</string>
  <key>NSAudioCaptureUsageDescription</key><string>The bars in the island move with the sound that plays. Eiland does not record, store or send any of it.</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>Eiland shows your events and tells you when one is about to start. It only reads them.</string>
  <key>NSDesktopFolderUsageDescription</key><string>When you drop a file on Eiland, the smaller or converted copy is saved next to the original.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>When you drop a file on Eiland, the smaller or converted copy is saved next to the original.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>When you drop a file on Eiland, the smaller or converted copy is saved next to the original.</string>
  <key>NSRemovableVolumesUsageDescription</key><string>When you drop a file on Eiland, the smaller or converted copy is saved next to the original.</string>
  <key>NSNetworkVolumesUsageDescription</key><string>When you drop a file on Eiland, the smaller or converted copy is saved next to the original.</string>
  <key>NSLocalNetworkUsageDescription</key><string>Eiland finds your Home Assistant in your own network and controls your home through it.</string>
  <key>NSBonjourServices</key><array><string>_home-assistant._tcp</string></array>
  <key>NSAppTransportSecurity</key><dict>
    <key>NSAllowsLocalNetworking</key><true/>
    <key>NSExceptionDomains</key><dict>
$(for name in $AT_HOME; do echo "      <key>$name</key><dict><key>NSIncludesSubdomains</key><true/><key>NSExceptionAllowsInsecureHTTPLoads</key><true/></dict>"; done)
    </dict>
  </dict>
</dict></plist>
P
# The texts that macOS shows for us, in Dutch. The app itself keeps its languages in the code.
mkdir -p "$APP/Contents/Resources/nl.lproj"
cat > "$APP/Contents/Resources/nl.lproj/InfoPlist.strings" <<P
"NSAppleEventsUsageDescription" = "Eiland toont de hoes en bedient de muziek en films die je afspeelt.";
"NSAudioCaptureUsageDescription" = "De balkjes in het eiland bewegen mee met het geluid dat speelt. Eiland neemt niets op, bewaart niets en verstuurt niets.";
"NSCalendarsFullAccessUsageDescription" = "Eiland toont je activiteiten en meldt wanneer er een begint. Het leest ze alleen.";
"NSDesktopFolderUsageDescription" = "Als je een bestand op Eiland sleept, komt de kleinere of omgezette kopie naast het origineel.";
"NSDocumentsFolderUsageDescription" = "Als je een bestand op Eiland sleept, komt de kleinere of omgezette kopie naast het origineel.";
"NSDownloadsFolderUsageDescription" = "Als je een bestand op Eiland sleept, komt de kleinere of omgezette kopie naast het origineel.";
"NSRemovableVolumesUsageDescription" = "Als je een bestand op Eiland sleept, komt de kleinere of omgezette kopie naast het origineel.";
"NSNetworkVolumesUsageDescription" = "Als je een bestand op Eiland sleept, komt de kleinere of omgezette kopie naast het origineel.";
"NSLocalNetworkUsageDescription" = "Eiland vindt je Home Assistant in je eigen netwerk en bedient daarmee je huis.";
P
xattr -cr "$APP"
SIGN=(codesign --force --options runtime)
if [ -n "${EILAND_CERTIFICATE:-}" ]; then
  # A release: with the certificate of make-certificate.sh, in a keychain that exists only for this. By that signature
  # Eiland recognizes its own updates, and macOS keeps the permissions.
  export PASS="$(uuidgen)"
  (umask 077; base64 -D <<< "$EILAND_CERTIFICATE" > "$STAGE/certificate.pem")
  /usr/bin/openssl pkcs12 -export -in "$STAGE/certificate.pem" -out "$STAGE/certificate.p12" -passout env:PASS -name Eiland
  IDENTITY="$(/usr/bin/openssl x509 -in "$STAGE/certificate.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')"
  security create-keychain -p "$PASS" "$KEYS"
  security unlock-keychain -p "$PASS" "$KEYS"
  security import "$STAGE/certificate.p12" -k "$KEYS" -P "$PASS" -T /usr/bin/codesign > /dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$PASS" "$KEYS" > /dev/null 2>&1
  SIGN+=(--keychain "$KEYS")
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    # An older macOS, as on GitHub, only finds a certificate in a keychain that is on the list. That Mac is thrown away
    # after this, so nobody's list changes.
    security list-keychains -d user -s "$KEYS" login.keychain-db
    security find-identity -p codesigning "$KEYS"
  fi
else
  # A real identity keeps macOS's permissions across rebuilds; without one, sign ad hoc.
  IDENTITY="${EILAND_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID/ {print $2; exit}')}"
  IDENTITY="${IDENTITY:--}"
fi
"${SIGN[@]}" --sign "$IDENTITY" "$APP/Contents/Helpers/eiland"
cat > "$STAGE/app.entitlements" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.automation.apple-events</key><true/>
  <key>com.apple.security.device.audio-input</key><true/>
  <key>com.apple.security.personal-information.calendars</key><true/>
</dict></plist>
P
"${SIGN[@]}" --entitlements "$STAGE/app.entitlements" --sign "$IDENTITY" "$APP"
codesign --verify --strict --deep "$APP"
rm -rf dist/Eiland.app
mkdir -p dist
ditto "$APP" dist/Eiland.app
if [ "$IDENTITY" = "-" ]; then echo "Signed ad hoc"; else echo "Signed with ${EILAND_CERTIFICATE:+the certificate of the releases, }$IDENTITY"; fi
echo "Done: $PWD/dist/Eiland.app"
