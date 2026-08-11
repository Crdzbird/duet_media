#!/usr/bin/env bash
# Device check for supportsObjectDetection (roadmap D6).
# Usage: tools/detection_capability_check.sh [device-serial]
#
# Runs integration_test/detection_capability_test.dart twice against the
# same device — once with duet_media_detection in the example's pubspec
# and once without — and requires the reported capability to DISAGREE
# between them. A flag that reads `true` in both builds would look
# perfectly healthy while telling apps nothing, which is the failure this
# check exists to catch.
#
# On Android the reported value comes from dlopen'ing
# libtensorflowlite_jni.so, so this exercises the real mechanism: the JNI
# entry point, the runtime binding, and the pigeon plumbing to Dart.
#
# No camera permission and no session — safe on a locked device.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EXAMPLE="$ROOT/duet_media/example"
PUBSPEC="$EXAMPLE/pubspec.yaml"
TEST=integration_test/detection_capability_test.dart
BACKUP="$(mktemp)"

DEVICE="${1:-$(adb devices | awk 'NR==2 {print $1}')}"
if [ -z "$DEVICE" ]; then
  echo "no device connected" >&2
  exit 1
fi
echo "device: $DEVICE"

cleanup() {
    cp "$BACKUP" "$PUBSPEC"
    rm -f "$BACKUP"
    (cd "$EXAMPLE" && flutter pub get >/dev/null 2>&1) || true
}
cp "$PUBSPEC" "$BACKUP"
trap cleanup EXIT

cd "$EXAMPLE"

echo
echo "=== with duet_media_detection (expect true) ==="
grep -q '^  duet_media_detection:' "$PUBSPEC" || {
    echo "FAIL: the example does not depend on duet_media_detection" >&2
    exit 1
}
flutter pub get >/dev/null
flutter test "$TEST" -d "$DEVICE" --dart-define=EXPECT_OBJECT_DETECTION=true

echo
echo "=== without duet_media_detection (expect false) ==="
sed -i.tmp '/^  duet_media_detection:$/,+1d' "$PUBSPEC"
rm -f "$PUBSPEC.tmp"
grep -q 'duet_media_detection' "$PUBSPEC" && {
    echo "FAIL: duet_media_detection survived the removal edit" >&2
    exit 1
}
flutter pub get >/dev/null
flutter test "$TEST" -d "$DEVICE" --dart-define=EXPECT_OBJECT_DETECTION=false

echo
echo "OK: supportsObjectDetection follows the pubspec in both directions"
