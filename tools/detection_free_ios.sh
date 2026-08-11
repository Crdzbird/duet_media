#!/usr/bin/env bash
# Builds the example for iOS WITHOUT duet_media_detection and asserts the
# TFLite runtime really is absent from the app binary (roadmap D5/D7).
#
# The iOS counterpart of tools/detection_free_build.sh, and it has to
# assert something different. On Android the runtime is a separate .so,
# so `unzip -l` can look for it. On iOS TensorFlowLiteC is a STATIC
# framework linked into the Runner binary, so there is no file to look
# for — the evidence is the absence of its SYMBOLS.
#
# That difference is the whole reason the iOS opt-in is compile-time:
# see the probe at the top of duet_media_ios.podspec.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EXAMPLE="$ROOT/duet_media/example"
PUBSPEC="$EXAMPLE/pubspec.yaml"
BACKUP="$(mktemp)"

cleanup() {
    cp "$BACKUP" "$PUBSPEC"
    rm -f "$BACKUP"
}
cp "$PUBSPEC" "$BACKUP"
trap cleanup EXIT

if ! grep -q '^  duet_media_detection:' "$PUBSPEC"; then
    echo "FAIL: no 'duet_media_detection:' dependency in $PUBSPEC" >&2
    echo "      The example must depend on it for this test to mean anything." >&2
    exit 1
fi
sed -i.tmp '/^  duet_media_detection:$/,+1d' "$PUBSPEC"
rm -f "$PUBSPEC.tmp"
if grep -q 'duet_media_detection' "$PUBSPEC"; then
    echo "FAIL: duet_media_detection survived the removal edit" >&2
    exit 1
fi

cd "$EXAMPLE"
flutter pub get
# Pod resolution is where the opt-in is decided, and a stale Pods/ would
# quietly reuse the previous answer.
rm -rf ios/Pods ios/Podfile.lock
flutter build ios --release --no-codesign

BIN="$EXAMPLE/build/ios/iphoneos/Runner.app/Runner"
[ -f "$BIN" ] || { echo "FAIL: no binary at $BIN" >&2; exit 1; }

tflite="$(nm "$BIN" 2>/dev/null | grep -ci 'tflite\|tensorflow' || true)"
# Positive control: a stripped, empty or wrong-path binary would report
# zero TFLite symbols too, and pass an absence test while proving
# nothing. duet_media_ios is statically linked into Runner, so its own
# symbols must be there.
ours="$(nm "$BIN" 2>/dev/null | grep -c 'detector_create' || true)"

echo
echo "detection-free binary: $BIN"
echo "  TFLite/TensorFlow symbols = $tflite (expected 0)"
echo "  detector_create           = $ours (expected >= 1)"

status=0
if [ "$tflite" -ne 0 ]; then
    echo "FAIL: TFLite symbols in a build without duet_media_detection" >&2
    nm "$BIN" | grep -i 'tflite\|tensorflow' | head >&2
    status=1
fi
if [ "$ours" -lt 1 ]; then
    echo "FAIL: the plugin's own symbols are missing — this binary proves nothing" >&2
    status=1
fi

[ "$status" -eq 0 ] && echo "OK: detection-free iOS build links no TFLite runtime"
exit "$status"
