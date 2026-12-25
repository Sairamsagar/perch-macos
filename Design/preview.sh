#!/bin/bash
# Render native layouts using isolated fixtures. No app connections or CLI calls.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
app="$tmp/Renderer.app/Contents"
out="${1:-$tmp/shots}"
mkdir -p "$app/MacOS" "$app/Resources" "$out"
swiftc -j "${QUINDEO_JOBS:-$(sysctl -n hw.ncpu)}" -swift-version 5 -D QUINDEO_PREVIEW -D QUINDEO_TEST -module-cache-path /tmp/quindeo-swift-cache Sources/*.swift Design/Preview.swift -o "$app/MacOS/Quindeo"
ditto --noextattr Assets "$app/Resources/Assets"
sed 's/local.quindeo.agentpanel/local.quindeo.renderer/' Info.plist > "$app/Info.plist"
"$app/MacOS/Quindeo" --preview "$out" "${2:-/}" "${3:-}"
echo "$out"
