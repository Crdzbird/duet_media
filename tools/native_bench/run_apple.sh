#!/usr/bin/env bash
# Runs the detector on the same fixed photo as run_android.sh on this Mac or in a
# booted iOS simulator, with the LiteRT build that Swift Package Manager gives to
# apps. Needs ffmpeg.
#
# Usage: tools/native_bench/run_apple.sh macos|simulator-udid [runs] [pace_ms]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WHERE="${1:?usage: $0 macos|simulator-udid [runs] [pace_ms]}"
RUNS="${2:-200}"
PACE="${3:-0}"
. "$ROOT/tools/native_bench/fixtures.sh"
. "$ROOT/tools/native_bench/apple_objects.sh"
raw_photo

if [ "$WHERE" = macos ]; then
  apple_objects macos
  RUN=()
else
  apple_objects simulator
  RUN=(xcrun simctl spawn "$WHERE")
fi
clang++ -O2 "${TARGET[@]}" -std=c++17 -fobjc-arc \
  -I"$NATIVE/include/duet_media_native" -I"$OBJ/stub" \
  -I"$DETECTION/Sources/duet_media_detection" \
  "$ROOT/tools/native_bench/apple_runtime.mm" \
  "$ROOT/tools/native_bench/detector_bench.cpp" "$OBJ"/*.o \
  "${LINK[@]}" -framework Foundation -o "$OBJ/detector_bench"

for config in "0 1" "0 2" "0 4" "3 1" "3 4"; do
  # shellcheck disable=SC2086
  set -- $config
  ${RUN[@]+"${RUN[@]}"} "$OBJ/detector_bench" \
    "$CACHE/model.tflite" "$CACHE/photo.bgra" 640 640 "$1" "$2" "$RUNS" "$PACE"
done
