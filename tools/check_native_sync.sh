#!/usr/bin/env bash
# The C++ detection core exists twice, because a published package cannot use files
# of another one. The Android copy is the one to edit. Fails when the Apple copy
# differs; --fix copies the files instead.
#
# Usage: tools/check_native_sync.sh [--fix]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FROM="$ROOT/duet_media_android/android/src/main/cpp"
TO="$ROOT/duet_media_darwin/darwin/duet_media_darwin/Sources/duet_media_native"

status=0
for path in "$FROM"/*.{cpp,h} "$FROM/third_party"; do
  name="$(basename "$path")"
  case "$name" in
    jni_*) continue ;;
    bridge.h) copy="$TO/include/duet_media_native/$name" ;;
    *) copy="$TO/$name" ;;
  esac
  if [ "${1:-}" = --fix ]; then
    rm -rf "$copy"
    cp -R "$path" "$copy"
  elif ! diff -r "$path" "$copy" >/dev/null 2>&1; then
    echo "DRIFT: $name differs from the Android copy" >&2
    status=1
  fi
done
[ "$status" -eq 0 ] && echo "native copies in sync"
exit "$status"
