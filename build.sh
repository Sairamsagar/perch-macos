#!/bin/bash
set -eu
cd "$(dirname "$0")"
# Sign before the macOS file provider adds Finder metadata in synced folders.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/Perch.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources" Site
export MACOSX_DEPLOYMENT_TARGET=14.0
swiftc -j 4 -swift-version 5 -module-cache-path /tmp/perch-swift-cache -O Sources/*.swift -o "$app/MacOS/Perch"
cp -X Info.plist "$app/"
ditto --noextattr Assets "$app/Resources/Assets"
cp -X Perch.icns "$app/Resources/"
codesign --force --sign - "$stage/Perch.app"
codesign --verify --strict "$stage/Perch.app"
ditto -c -k --keepParent "$stage/Perch.app" Site/Perch.zip
# Only the ZIP stays here. An unpacked copy would show up in Spotlight as a second Perch.
echo "Built Site/Perch.zip"
