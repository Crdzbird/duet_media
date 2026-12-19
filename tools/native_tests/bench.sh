#!/usr/bin/env bash
# Times the separable(+NEON where available) resampler against the reference
# 2D implementation. Built -O2 WITHOUT sanitizers - sanitized timings are
# meaningless. Host arm64 (Apple Silicon) exercises the NEON path natively.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SRC="$ROOT/duet_media_android/android/src/main/cpp"
OUT="${TMPDIR:-/tmp}/duet_media_native_bench"

CXX="${CXX:-c++}"

"$CXX" -std=c++17 -O2 -DNDEBUG \
    -I"$SRC" \
    "$ROOT/tools/native_tests/native_tests.cpp" \
    "$SRC/bridge.cpp" \
    "$SRC/motion_detector.cpp" \
    "$SRC/human_detector.cpp" \
    -o "$OUT"

"$OUT" --bench
