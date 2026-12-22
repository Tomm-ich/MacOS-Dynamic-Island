#!/bin/bash
# Builds dist/Eiland.app for this Mac. EILAND_ARCHS="arm64 x86_64" makes one app for every Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=3.0
BUILD=6
# Sign outside Documents: iCloud adds file attributes there that codesign refuses.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Eiland.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
# One architecture at a time: both at once needs all of Xcode instead of the Command Line Tools.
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
  <key>NSServices</key><array><dict>
    <key>NSMenuItem</key><dict><key>default</key><string>Add to Notepad</string></dict>
    <key>NSMessage</key><string>addToNotes</string>
    <key>NSPortName</key><string>Eiland</string>
    <key>NSSendTypes</key><array><string>public.utf8-plain-text</string><string>public.url</string></array>
    <key>NSSendFileTypes</key><array><string>public.item</string></array>
  </dict></array>
  <key>NSAppleEventsUsageDescription</key><string>Eiland shows the artwork and controls the music you play.</string>
</dict></plist>
P
# The two texts that macOS shows for us, in Dutch. The app itself keeps its languages in the code.
mkdir -p "$APP/Contents/Resources/en.lproj" "$APP/Contents/Resources/nl.lproj"
echo '"Add to Notepad" = "Add to Notepad";' > "$APP/Contents/Resources/en.lproj/ServicesMenu.strings"
echo '"Add to Notepad" = "Zet op kladblok";' > "$APP/Contents/Resources/nl.lproj/ServicesMenu.strings"
echo '"NSAppleEventsUsageDescription" = "Eiland toont de albumhoes en bedient de muziek die je afspeelt.";' > "$APP/Contents/Resources/nl.lproj/InfoPlist.strings"
xattr -cr "$APP"
# A real identity keeps macOS's permissions across rebuilds; without one, sign ad hoc.
IDENTITY="${EILAND_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID/ {print $2; exit}')}"
IDENTITY="${IDENTITY:--}"
codesign --force --options runtime --sign "$IDENTITY" "$APP/Contents/Helpers/eiland"
cat > "$STAGE/app.entitlements" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.automation.apple-events</key><true/></dict></plist>
P
codesign --force --options runtime --entitlements "$STAGE/app.entitlements" --sign "$IDENTITY" "$APP"
codesign --verify --strict --deep "$APP"
rm -rf dist/Eiland.app
mkdir -p dist
ditto "$APP" dist/Eiland.app
[ "$IDENTITY" = "-" ] && echo "Signed ad hoc" || echo "Signed with your own certificate"
echo "Done: $PWD/dist/Eiland.app"
