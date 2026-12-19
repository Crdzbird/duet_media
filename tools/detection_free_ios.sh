#!/usr/bin/env bash
# Builds the example for iOS without duet_media_detection and checks that the app
# has no TensorFlow Lite runtime: no LiteRT framework and no function of its C API.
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
rm -rf build/ios
flutter build ios --release --no-codesign

APP="$EXAMPLE/build/ios/iphoneos/Runner.app"
[ -f "$APP/Runner" ] || { echo "FAIL: no binary in $APP" >&2; exit 1; }

# Symbol names are saved first: grep -q on a pipe would stop nm early.
SYMBOLS="$(nm "$APP/Runner" 2>/dev/null || true)"
runtime="$(grep -c ' _TfLite' <<<"$SYMBOLS" || true)"
# Without our own symbols the binary would prove nothing.
ours="$(grep -c 'detector_create' <<<"$SYMBOLS" || true)"
echo "TensorFlow Lite functions: $runtime (expected 0), detector_create: $ours (expected 1 or more)"

status=0
if [ "$runtime" -ne 0 ] || [ -d "$APP/Frameworks/CLiteRT.framework" ]; then
    echo "FAIL: the runtime is in a build without duet_media_detection" >&2
    status=1
fi
if [ "$ours" -lt 1 ]; then
    echo "FAIL: the plugin's own symbols are missing" >&2
    status=1
fi
[ "$status" -eq 0 ] && echo "OK: the iOS build without detection has no runtime"
exit "$status"
