#!/usr/bin/env bash
# Builds the example WITHOUT duet_media_detection and asserts the TFLite
# runtime really is absent from the APK (roadmap D7).
#
# This is the configuration that pays for Part 3 — 4.41 MB per ABI — and
# it is exactly the kind of second configuration that rots silently: the
# default build keeps working, so nothing fails until an app that omits
# the package tries to ship. A build that merely succeeds is not enough
# evidence, so the runtime's absence is asserted against the APK itself.
#
# The example declares duet_media_detection as a path dependency, so the
# opt-out is modelled by removing that dependency and building the same
# app — which is what an app author does.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EXAMPLE="$ROOT/duet_media/example"
PUBSPEC="$EXAMPLE/pubspec.yaml"
BACKUP="$(mktemp)"

# Restore the pubspec whatever happens — this script is meant to be
# runnable on a working tree, not just a disposable CI checkout.
cleanup() {
    cp "$BACKUP" "$PUBSPEC"
    rm -f "$BACKUP"
}
cp "$PUBSPEC" "$BACKUP"
trap cleanup EXIT

# Drop the dependency and its path line. Fail loudly if the pubspec has
# been reshaped and the edit no longer matches, rather than "passing" by
# testing a build that still carries the runtime.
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
flutter build apk --release --target-platform android-arm64

APK="$EXAMPLE/build/app/outputs/flutter-apk/app-release.apk"
[ -f "$APK" ] || { echo "FAIL: no APK at $APK" >&2; exit 1; }

listing="$(unzip -l "$APK")"
tflite="$(printf '%s\n' "$listing" | grep -ciE 'tensorflowlite|litert' || true)"
# Positive control: without this, a broken/empty APK or a typo'd pattern
# would pass the assertion above by finding nothing at all.
ours="$(printf '%s\n' "$listing" | grep -c libduet_media_native.so || true)"

echo
echo "detection-free APK: $APK"
echo "  LiteRT library entries   = $tflite (expected 0)"
echo "  libduet_media_native.so  = $ours (expected >= 1)"

status=0
if [ "$tflite" -ne 0 ]; then
    echo "FAIL: the TFLite runtime is in an APK built without duet_media_detection" >&2
    printf '%s\n' "$listing" | grep -iE 'tensorflowlite|litert' >&2
    status=1
fi
if [ "$ours" -lt 1 ]; then
    echo "FAIL: libduet_media_native.so is missing — this APK proves nothing" >&2
    status=1
fi

[ "$status" -eq 0 ] && echo "OK: detection-free build ships no TFLite runtime"
exit "$status"
