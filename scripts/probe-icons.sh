#!/bin/sh
# Builds and runs probe-icons.swift with the services of the app itself. Needs `swift build` first.
set -e
cd "$(dirname "$0")/.."
out=.build/probe-icons
mkdir -p "$out"
cp scripts/probe-icons.swift "$out/main.swift"
swiftc -swift-version 5 -I .build/debug "$out/main.swift" Sources/Eiland/Services/MenuBarRoom.swift \
    Sources/Eiland/Services/IconSpacer.swift .build/debug/EilandCore.o -o "$out/probe-icons"
exec "$out/probe-icons" "$@"
