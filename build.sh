#!/bin/bash
set -eu
cd "$(dirname "$0")"
# Sign before the macOS file provider adds Finder metadata in synced folders.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/Quindeo.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources" Site
export MACOSX_DEPLOYMENT_TARGET=14.0
swiftc -j "${QUINDEO_JOBS:-$(sysctl -n hw.ncpu)}" -swift-version 5 -module-cache-path /tmp/quindeo-swift-cache -O Sources/*.swift -o "$app/MacOS/Quindeo"
cp -X Info.plist "$app/"
ditto --noextattr Assets "$app/Resources/Assets"
cp -X Quindeo.icns "$app/Resources/"
# macOS forgets the permissions of an ad hoc signed app after every build. A certificate of your own
# with this name keeps them. See BUILDING.md. Without one, the build is signed ad hoc.
sign=$(security find-identity -p codesigning 2>/dev/null | awk '/"(Quindeo|Perch) Local Signing"/ {print $2; exit}') || sign=""
codesign --force --sign "${sign:--}" "$stage/Quindeo.app"
codesign --verify --strict "$stage/Quindeo.app"
ditto -c -k --keepParent "$stage/Quindeo.app" Site/Quindeo.zip
# Only the ZIP stays here. An unpacked copy would show up in Spotlight as a second Quindeo.
echo "Built Site/Quindeo.zip"
