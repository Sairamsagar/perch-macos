#!/bin/bash
set -eu
cd "$(dirname "$0")"
bin=$(mktemp -d)
export PERCH_TEST_SOCKET_ROOT
PERCH_TEST_SOCKET_ROOT=$(mktemp -d /tmp/perch-bridge.XXXXXX)
trap 'rm -rf "$bin" "$PERCH_TEST_SOCKET_ROOT"' EXIT
swiftc -j 4 -D PERCH_TEST -module-cache-path /tmp/perch-swift-cache $(find Sources -name "*.swift" ! -name main.swift -print) Tests/main.swift Tests/Work.swift -o "$bin/check"
# The two halves share nothing, so they run side by side.
"$bin/check" --work > "$bin/work.log" 2>&1 & work=$!
status=0
"$bin/check" "$@" || status=$?
wait "$work" || status=$?
cat "$bin/work.log"
exit "$status"
