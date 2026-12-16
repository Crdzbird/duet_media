#!/usr/bin/env bash
# Host-side tests for the Swift live frame geometry and its Core Image crop,
# shared by iOS and macOS,
# plus a check that the macOS copies of the live frame sources still match
# the iOS ones (they differ only in the Flutter import), plus the iOS camera
# loss reasons, built for Mac Catalyst because the interruption reasons are
# not available to plain macOS code, and the recording sound checks of both
# MediaFileWriter copies.
#
# Usage: tools/swift_tests/run_tests.sh [simulator-udid]
# With a booted iOS simulator's id, the iOS writer's sound checks also run
# inside that simulator.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IOS="$ROOT/duet_media_ios/ios/duet_media_ios/Sources/duet_media_ios"
MAC="$ROOT/duet_media_macos/macos/Classes"
OUT="${TMPDIR:-/tmp}/duet_media_swift_tests"

diff "$IOS/LiveFrameGeometry.swift" "$MAC/LiveFrameGeometry.swift"
diff "$IOS/LiveFrameImage.swift" "$MAC/LiveFrameImage.swift"
diff "$IOS/PhotoCaptureDelegate.swift" "$MAC/PhotoCaptureDelegate.swift"
diff "$IOS/RecordingAutoStop.swift" "$MAC/RecordingAutoStop.swift"
diff "$IOS/PendingCameraSwitch.swift" "$MAC/PendingCameraSwitch.swift"
diff "$IOS/DuetMediaApi.g.swift" "$MAC/DuetMediaApi.g.swift"
diff <(sed 's/^@preconcurrency import Flutter$/IMPORT/' "$IOS/FlutterCameraTexture.swift") \
     <(sed 's/^@preconcurrency import FlutterMacOS$/IMPORT/' "$MAC/FlutterCameraTexture.swift")
diff <(sed 's/^@preconcurrency import Flutter$/IMPORT/' "$IOS/FrameStreamer.swift") \
     <(sed 's/^@preconcurrency import FlutterMacOS$/IMPORT/' "$MAC/FrameStreamer.swift")

swiftc -O "$IOS/LiveFrameGeometry.swift" "$IOS/LiveFrameImage.swift" \
    "$ROOT/tools/swift_tests/main.swift" \
    -o "$OUT"
"$OUT"

swiftc "$IOS/RecordingAutoStop.swift" \
    "$ROOT/tools/swift_tests/recording_auto_stop/main.swift" \
    -o "$OUT.auto_stop"
"$OUT.auto_stop"

swiftc "$IOS/PendingCameraSwitch.swift" \
    "$ROOT/tools/swift_tests/camera_switch/main.swift" \
    -o "$OUT.camera_switch"
"$OUT.camera_switch"

SDK="$(xcrun --show-sdk-path --sdk macosx)"
swiftc -target "$(uname -m)-apple-ios17.0-macabi" -sdk "$SDK" \
    -Fsystem "$SDK/System/iOSSupport/System/Library/Frameworks" \
    "$IOS/CameraLossReason.swift" \
    "$ROOT/tools/swift_tests/camera_loss/main.swift" \
    -o "$OUT-camera-loss"
"$OUT-camera-loss"

SOUND="$ROOT/tools/swift_tests/recording_sound/main.swift"
swiftc -O "$IOS/MediaFileWriter.swift" "$SOUND" -o "$OUT.sound_ios"
"$OUT.sound_ios"
swiftc -O "$MAC/MediaFileWriter.swift" "$SOUND" -o "$OUT.sound_macos"
"$OUT.sound_macos"

if [ -n "${1:-}" ]; then
    SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
    swiftc -O -sdk "$SDK" -target "$(uname -m)-apple-ios15.0-simulator" \
        "$IOS/MediaFileWriter.swift" "$SOUND" -o "$OUT.sound_simulator"
    xcrun simctl spawn "$1" "$OUT.sound_simulator"
fi
