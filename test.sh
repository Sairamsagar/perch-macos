#!/bin/bash
set -eu
cd "$(dirname "$0")"
bin=$(mktemp -d)
export QUINDEO_TEST_SOCKET_ROOT
QUINDEO_TEST_SOCKET_ROOT=$(mktemp -d /tmp/quindeo-bridge.XXXXXX)
parts="work share accounts remote phone hostile costs top trust five six options ways tools helpers forges reading diffs sorting writing window"
# Settings live under the program's name, so each part gets a name of its own and none sees another's.
forget() { for part in $parts main; do defaults delete "quindeo-check-$part" >/dev/null 2>&1 || true; done; }
trap 'forget; rm -rf "$bin" "$QUINDEO_TEST_SOCKET_ROOT"' EXIT
files="$(find Sources -name "*.swift" ! -name main.swift -print) Tests/main.swift Tests/Work.swift Tests/Share.swift Tests/Reach.swift Tests/Prices.swift Tests/Later.swift Tests/Reading.swift Tests/Diffs.swift Tests/Sorting.swift Tests/Writing.swift Tests/Window.swift"
flags=(-j "${QUINDEO_JOBS:-$(sysctl -n hw.ncpu)}" -D QUINDEO_TEST -module-name check -module-cache-path /tmp/quindeo-swift-cache)
if [ -n "${CI:-}" ] || ! command -v lockf >/dev/null; then
  swiftc "${flags[@]}" $files -o "$bin/check"
else
  # Keep each file's result between runs, so the next run only compiles what changed.
  # The compiler starts over when a path differs, so each checkout has one folder. Runs in it take turns.
  kept="$(getconf DARWIN_USER_TEMP_DIR)quindeo-check-$(pwd -P | shasum | cut -c1-12)"
  mkdir -p "$kept"
  {
    printf '{"": {"swift-dependencies": "%s/all.swiftdeps"}' "$kept"
    for file in $files; do
      name="$kept/$(echo "$file" | tr / _)"
      printf ',\n"%s": {"object": "%s.o", "swift-dependencies": "%s.swiftdeps", "dependencies": "%s.d"}' "$file" "$name" "$name" "$name"
    done
    printf '}\n'
  } > "$bin/files.json"
  lockf -k "$kept/lock" bash -c 'kept=$1 bin=$2; shift 2; cp "$bin/files.json" "$kept/" && swiftc -incremental -output-file-map "$kept/files.json" "$@" -o "$kept/check" && cp "$kept/check" "$bin/check"' _ "$kept" "$bin" "${flags[@]}" $files
fi
# The parts share nothing, so they run side by side. Each has its own folder for Quindeo's files.
forget
for part in $parts; do
  mkdir -m 700 "$QUINDEO_TEST_SOCKET_ROOT/$part"
  ln "$bin/check" "$bin/quindeo-check-$part"
  QUINDEO_TEST_SOCKET_ROOT="$QUINDEO_TEST_SOCKET_ROOT/$part" "$bin/quindeo-check-$part" "--$part" > "$bin/$part.log" 2>&1 & echo $! > "$bin/$part.pid"
done
status=0
ln "$bin/check" "$bin/quindeo-check-main"
"$bin/quindeo-check-main" "$@" || status=$?
for part in $parts; do
  wait "$(cat "$bin/$part.pid")" || status=$?
  cat "$bin/$part.log"
done
exit "$status"
