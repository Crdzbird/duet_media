#!/usr/bin/env bash
# Builds the example as a RELEASE APK and asserts that every native method
# jni_bridge.cpp registers still exists in the dex after R8.
#
# JNI_OnLoad registers the whole method table with one RegisterNatives
# call. If R8 removes a single Kotlin `external` declaration (it removes
# any that no Kotlin code calls unless a keep rule says otherwise), that
# call fails, JNI_OnLoad returns JNI_ERR and the native library does not
# load at all. Debug and profile builds do not run R8, so only a release
# build can catch it.
#
# Usage: tools/release_jni_check.sh [--no-build]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EXAMPLE="$ROOT/duet_media/example"
BRIDGE="$ROOT/duet_media_android/android/src/main/cpp/jni_bridge.cpp"
APK="$EXAMPLE/build/app/outputs/flutter-apk/app-release.apk"
CLASS="ni/devotion/duet_media/NativeDetector"

if [ "${1:-}" != "--no-build" ]; then
    cd "$EXAMPLE"
    flutter pub get
    flutter build apk --release --target-platform android-arm64
fi
[ -f "$APK" ] || { echo "FAIL: no APK at $APK" >&2; exit 1; }

# The registered names are read from the C++ table itself, so a method
# added there is checked without touching this script.
methods="$(grep -oE '"n[A-Z][A-Za-z]*"' "$BRIDGE" | tr -d '"' | sort -u)"
[ -n "$methods" ] || { echo "FAIL: no native methods found in $BRIDGE" >&2; exit 1; }

# The strings go to a file and grep reads the file: with pipefail on,
# `printf ... | grep -q` fails whenever grep matches early and closes the
# pipe, which would turn every hit into a miss.
DEX_DIR="$(mktemp -d)"
trap 'rm -rf "$DEX_DIR"' EXIT
unzip -o -q "$APK" 'classes*.dex' -d "$DEX_DIR"
DEX_STRINGS="$DEX_DIR/strings.txt"
strings -a "$DEX_DIR"/classes*.dex > "$DEX_STRINGS"

# LiteRT depends on Google Play libraries that bring WorkManager. It starts with
# the app, and R8 breaks its database, so the app crashes before the first frame.
# duet_media_detection leaves those libraries out.
if grep -q 'androidx[/.]work[/.]' "$DEX_STRINGS"; then
    echo "FAIL: WorkManager is in the release APK; see duet_media_detection" >&2
    exit 1
fi
echo "ok: no WorkManager in the release APK"

# Positive control: if the class itself is missing or renamed, every
# method check below would be meaningless.
if ! grep -q "$CLASS" "$DEX_STRINGS"; then
    echo "FAIL: $CLASS is not in the release dex (renamed or removed by R8)" >&2
    exit 1
fi

status=0
for method in $methods; do
    if grep -qE "^.?${method}\$" "$DEX_STRINGS"; then
        echo "  kept     $method"
    else
        echo "  MISSING  $method" >&2
        status=1
    fi
done

if [ "$status" -ne 0 ]; then
    echo "FAIL: R8 removed a native method that RegisterNatives needs." >&2
    echo "      Check duet_media_android/android/consumer-rules.pro." >&2
    exit 1
fi
echo "OK: every registered native method survives R8"
