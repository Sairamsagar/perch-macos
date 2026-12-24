#!/bin/bash
set -eu
cd "$(dirname "$0")"
bin=$(mktemp -d)
export QUINDEO_TEST_SOCKET_ROOT
QUINDEO_TEST_SOCKET_ROOT=$(mktemp -d /tmp/quindeo-bridge.XXXXXX)
trap 'rm -rf "$bin" "$QUINDEO_TEST_SOCKET_ROOT"' EXIT
swiftc -j 4 -D QUINDEO_TEST -module-cache-path /tmp/quindeo-swift-cache $(find Sources -name "*.swift" ! -name main.swift -print) Tests/main.swift Tests/Work.swift Tests/Share.swift Tests/Reach.swift Tests/Prices.swift Tests/Later.swift Tests/Reading.swift Tests/Diffs.swift Tests/Sorting.swift Tests/Writing.swift Tests/Window.swift -o "$bin/check"
# The parts share nothing, so they run side by side. Each has its own folder for Quindeo's files.
parts="work share accounts remote phone hostile costs top trust five six options ways tools helpers forges reading diffs sorting writing window"
for part in $parts; do
  mkdir -m 700 "$QUINDEO_TEST_SOCKET_ROOT/$part"
  QUINDEO_TEST_SOCKET_ROOT="$QUINDEO_TEST_SOCKET_ROOT/$part" "$bin/check" "--$part" > "$bin/$part.log" 2>&1 & echo $! > "$bin/$part.pid"
done
status=0
"$bin/check" "$@" || status=$?
for part in $parts; do
  wait "$(cat "$bin/$part.pid")" || status=$?
  cat "$bin/$part.log"
done
exit "$status"
