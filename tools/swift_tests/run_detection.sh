#!/usr/bin/env bash
# Runs a photo through the Swift analyzer, the C++ core and the real model on this
# Mac, with and without the detection runtime. Needs no camera and no app.
# Downloads the model and the runtime on the first run.
#
# Usage: tools/swift_tests/run_detection.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SWIFT="$ROOT/duet_media_darwin/darwin/duet_media_darwin/Sources/duet_media_darwin"
. "$ROOT/tools/native_bench/fixtures.sh"
. "$ROOT/tools/native_bench/apple_objects.sh"
apple_objects macos

ENGINE="$(dirname "$(readlink -f "$(command -v flutter)")")/cache/artifacts/engine"
[ -d "$ENGINE/darwin-x64/FlutterMacOS.xcframework" ] || flutter precache --macos >/dev/null
FLUTTER="$(ls -d "$ENGINE"/darwin-x64/FlutterMacOS.xcframework/macos-*/ | head -1)"

build() {
  swiftc -O "${TARGET[@]:0:2}" -sdk "${TARGET[3]}" \
    -I "$NATIVE/include" -F "$FLUTTER" -framework FlutterMacOS \
    -Xlinker -rpath -Xlinker "$FLUTTER" -lc++ \
    "$SWIFT"/{FrameAnalyzer,DetectionRuntime,DuetMediaApi.g}.swift \
    "$ROOT/tools/swift_tests/detection/main.swift" \
    "$OBJ"/{bridge,motion_detector,human_detector,object_detector,tflite_runtime}.o "$@"
}
build "$OBJ/detection_plugin.o" "${LINK[@]}" -o "$OBJ/linked"
"$OBJ/linked" "$CACHE/model.tflite" "$CACHE/photo.png"
build -o "$OBJ/absent"
"$OBJ/absent" "$CACHE/model.tflite" "$CACHE/photo.png" absent
