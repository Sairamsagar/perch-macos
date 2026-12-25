#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
stage=$(mktemp -d)
app="$stage/Motion.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
swiftc -O -j "${QUINDEO_JOBS:-$(sysctl -n hw.ncpu)}" -swift-version 5 -D QUINDEO_MOTION -D QUINDEO_TEST -module-cache-path /tmp/quindeo-swift-cache Sources/*.swift Tests/MotionProbe.swift -o "$app/MacOS/Quindeo"
ditto --noextattr Assets "$app/Resources/Assets"
sed 's/local.quindeo.agentpanel/local.quindeo.motiontest/; /CFBundleName/s/>Quindeo</>Quindeo Motion</' Info.plist > "$app/Info.plist"
echo "$app/MacOS/Quindeo"
if [ "${1:-}" != compile ]; then "$app/MacOS/Quindeo" --motion "$@"; fi
