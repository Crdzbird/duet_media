#!/usr/bin/env bash
# Tests of the Swift code that needs no camera: live frame geometry and its Core
# Image crop, recording limits, camera switches, camera loss reasons (built for Mac
# Catalyst, because plain macOS has no interruption reasons) and recording sound.
#
# Usage: tools/swift_tests/run_tests.sh [simulator-udid]
# With a booted iOS simulator's id, the sound checks also run inside it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SWIFT="$ROOT/duet_media_darwin/darwin/duet_media_darwin/Sources/duet_media_darwin"
OUT="${TMPDIR:-/tmp}/duet_media_swift_tests"

swiftc -O "$SWIFT/LiveFrameGeometry.swift" "$SWIFT/LiveFrameImage.swift" \
    "$ROOT/tools/swift_tests/main.swift" \
    -o "$OUT"
"$OUT"

swiftc "$SWIFT/RecordingAutoStop.swift" \
    "$ROOT/tools/swift_tests/recording_auto_stop/main.swift" \
    -o "$OUT.auto_stop"
"$OUT.auto_stop"

swiftc "$SWIFT/PendingCameraSwitch.swift" \
    "$ROOT/tools/swift_tests/camera_switch/main.swift" \
    -o "$OUT.camera_switch"
"$OUT.camera_switch"

SDK="$(xcrun --show-sdk-path --sdk macosx)"
swiftc -target "$(uname -m)-apple-ios17.0-macabi" -sdk "$SDK" \
    -Fsystem "$SDK/System/iOSSupport/System/Library/Frameworks" \
    "$SWIFT/iOS/CameraLossReason.swift" \
    "$ROOT/tools/swift_tests/camera_loss/main.swift" \
    -o "$OUT-camera-loss"
"$OUT-camera-loss"

SOUND="$ROOT/tools/swift_tests/recording_sound/main.swift"
swiftc -O "$SWIFT/MediaFileWriter.swift" "$SOUND" -o "$OUT.sound"
"$OUT.sound"

if [ -n "${1:-}" ]; then
    SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
    swiftc -O -sdk "$SDK" -target "$(uname -m)-apple-ios15.0-simulator" \
        "$SWIFT/MediaFileWriter.swift" "$SOUND" -o "$OUT.sound_simulator"
    xcrun simctl spawn "$1" "$OUT.sound_simulator"
fi
