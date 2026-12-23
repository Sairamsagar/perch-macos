#!/bin/bash
# Render native layouts using isolated fixtures. No app connections or CLI calls.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
app="$tmp/Renderer.app/Contents"
out="${1:-$tmp/shots}"
mkdir -p "$app/MacOS" "$app/Resources" "$out"
swiftc -j 4 -swift-version 5 -D PERCH_PREVIEW -D PERCH_TEST -module-cache-path /tmp/perch-swift-cache Sources/*.swift Design/Preview.swift -o "$app/MacOS/Perch"
ditto --noextattr Assets "$app/Resources/Assets"
sed 's/local.perch.agentpanel/local.perch.renderer/' Info.plist > "$app/Info.plist"
"$app/MacOS/Perch" --preview "$out" "${2:-/}" "${3:-}"
echo "$out"
