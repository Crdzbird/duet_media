#!/usr/bin/env bash
# Runs the checks CI runs that need no emulator and no platform build:
# formatting, analysis, Dart tests, native tests, copies and spelling.
#
# Usage: tools/check.sh
set -uo pipefail
cd "$(dirname "$0")/.."
status=0
run() {
  local name="$1"
  shift
  if out="$("$@" 2>&1)"; then
    echo "ok    $name"
  else
    echo "FAIL  $name"
    echo "$out" | tail -25
    status=1
  fi
}

PACKAGES="duet_media_platform_interface duet_media duet_media_android
  duet_media_darwin duet_media_detection"
for p in $PACKAGES examples/camera_only examples/detection; do
  pushd "$p" >/dev/null
  run "$p pub get" flutter pub get
  run "$p format" dart format --output=none --set-exit-if-changed .
  run "$p analyze" flutter analyze --no-pub
  [ -d test ] && run "$p test" flutter test --no-pub
  popd >/dev/null
done
run "native copies" ./tools/check_native_sync.sh
run "native tests" ./tools/native_tests/run_tests.sh
if [ "$(uname)" = Darwin ]; then
  run "swift tests" ./tools/swift_tests/run_tests.sh
  run "swift detection" ./tools/swift_tests/run_detection.sh
fi
if command -v bunx >/dev/null; then
  run "spelling" bunx --bun cspell@9 --no-progress \
    --config .github/cspell.json "**/*.md"
fi
exit "$status"
