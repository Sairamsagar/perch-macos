#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
stage=$(mktemp -d)
app="$stage/Motion.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
swiftc -O -j 4 -swift-version 5 -D PERCH_MOTION -D PERCH_TEST -module-cache-path /tmp/perch-swift-cache Sources/*.swift Tests/MotionProbe.swift -o "$app/MacOS/Perch"
ditto --noextattr Assets "$app/Resources/Assets"
sed 's/local.perch.agentpanel/local.perch.motiontest/; /CFBundleName/s/>Perch</>Perch Motion</' Info.plist > "$app/Info.plist"
echo "$app/MacOS/Perch"
if [ "${1:-}" != compile ]; then "$app/MacOS/Perch" --motion "$@"; fi
