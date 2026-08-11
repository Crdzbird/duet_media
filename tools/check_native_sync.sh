#!/usr/bin/env bash
# Guards the vendored copies of the native detection core against drift.
# The Android package owns the canonical copy; the iOS package embeds a
# byte-identical one, and the macOS package embeds the TFLite-free subset
# (no object_detector/resample). Exits 1 (listing drift) when they differ.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ANDROID="$ROOT/duet_media_android/android/src/main/cpp"
IOS="$ROOT/duet_media_ios/ios/duet_media_ios/Sources/duet_media_native"
MACOS="$ROOT/duet_media_macos/macos/Classes/native"

status=0
# tflite_runtime.h is in this list but tflite_runtime.cpp is NOT: the
# header is included unconditionally by object_detector.cpp and must
# therefore exist wherever that file compiles, but its whole body is
# behind `#if defined(__ANDROID__) && defined(GUARD_NEST_TFLITE)`, so on
# Apple it is inert. The .cpp is the dlopen implementation and is Android
# -only — copying it would try to bind symbols that iOS links statically.
for f in bridge.cpp detector_context.h \
         motion_detector.cpp motion_detector.h \
         human_detector.cpp human_detector.h \
         object_detector.cpp object_detector.h \
         tflite_runtime.h resample.h; do
    if ! cmp -s "$ANDROID/$f" "$IOS/$f"; then
        echo "DRIFT: $f differs between the Android and iOS copies" >&2
        status=1
    fi
done

# bridge.h lives under include/duet_media_native/ on the iOS side.
if ! cmp -s "$ANDROID/bridge.h" \
            "$IOS/include/duet_media_native/bridge.h"; then
    echo "DRIFT: bridge.h differs between the Android and iOS copies" >&2
    status=1
fi

# macOS subset (motion/human only — no TFLite, no resampler).
for f in bridge.cpp detector_context.h \
         motion_detector.cpp motion_detector.h \
         human_detector.cpp human_detector.h; do
    if ! cmp -s "$ANDROID/$f" "$MACOS/$f"; then
        echo "DRIFT: $f differs between the Android and macOS copies" >&2
        status=1
    fi
done
if ! cmp -s "$ANDROID/bridge.h" \
            "$MACOS/include/duet_media_native/bridge.h"; then
    echo "DRIFT: bridge.h differs between the Android and macOS copies" >&2
    status=1
fi

if [ "$status" -eq 0 ]; then
    echo "native copies in sync"
fi
exit "$status"
