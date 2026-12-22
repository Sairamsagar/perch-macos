#!/bin/bash
set -eu
cd "$(dirname "$0")"
bin=$(mktemp -d)
export PERCH_TEST_SOCKET_ROOT
PERCH_TEST_SOCKET_ROOT=$(mktemp -d /tmp/perch-bridge.XXXXXX)
trap 'rm -rf "$bin" "$PERCH_TEST_SOCKET_ROOT"' EXIT
swiftc -j 4 -D PERCH_TEST -module-cache-path /tmp/perch-swift-cache $(find Sources -name "*.swift" ! -name main.swift -print) Tests/main.swift -o "$bin/check"
"$bin/check" "$@"
