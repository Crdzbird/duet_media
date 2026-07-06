#!/usr/bin/env bash
# Builds and runs the host-side native unit tests against the Android copy
# of the C++ core (the iOS copy is byte-identical — enforced by
# tools/check_native_sync.sh).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SRC="$ROOT/duet_media_android/android/src/main/cpp"
OUT="${TMPDIR:-/tmp}/duet_media_native_tests"

CXX="${CXX:-c++}"

"$CXX" -std=c++17 -O1 -g -fsanitize=address,undefined \
    -I"$SRC" \
    "$ROOT/tools/native_tests/native_tests.cpp" \
    "$SRC/bridge.cpp" \
    "$SRC/motion_detector.cpp" \
    "$SRC/human_detector.cpp" \
    -o "$OUT"

"$OUT"
