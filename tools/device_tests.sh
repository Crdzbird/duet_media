#!/usr/bin/env bash
# Runs integration tests from duet_media/example on one Android device or
# emulator, granting the camera and microphone permissions while they run.
#
# Usage: tools/device_tests.sh [-d serial] [-x "extra flutter args"] test...
#   tools/device_tests.sh -d emulator-5580 hardware_smoke session_races
#
# `flutter test` uninstalls the app before it installs it, which drops every
# grant, so the grant has to be repeated until the test opens the camera.
set -uo pipefail
cd "$(dirname "$0")/../duet_media/example"

DEVICE=""
EXTRA=""
while getopts "d:x:" opt; do
  case "$opt" in
    d) DEVICE="$OPTARG" ;;
    x) EXTRA="$OPTARG" ;;
    *) exit 2 ;;
  esac
done
shift $((OPTIND - 1))
[ $# -gt 0 ] || { echo "no test named" >&2; exit 2; }
DEVICE="${DEVICE:-$(adb devices | awk 'NR==2 {print $1}')}"
[ -n "$DEVICE" ] || { echo "no device connected" >&2; exit 1; }

APP_ID=com.example.duet_media.example
adb -s "$DEVICE" shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
adb -s "$DEVICE" shell wm dismiss-keyguard >/dev/null 2>&1 || true
sleep 1
if adb -s "$DEVICE" shell dumpsys window 2>/dev/null |
    grep -q "mDreamingLockscreen=true"; then
  echo "error: $DEVICE is locked, unlock it and run this again" >&2
  exit 1
fi

(
  while true; do
    for p in CAMERA RECORD_AUDIO POST_NOTIFICATIONS READ_EXTERNAL_STORAGE \
      WRITE_EXTERNAL_STORAGE; do
      adb -s "$DEVICE" shell pm grant "$APP_ID" "android.permission.$p" \
        >/dev/null 2>&1 || true
    done
    sleep 0.2
  done
) &
GRANTER=$!
cleanup() {
  kill "$GRANTER" 2>/dev/null || true
  # Large copies that latency_test saves to the gallery.
  adb -s "$DEVICE" shell rm -rf /sdcard/Movies/duet_media_latency \
    /sdcard/DCIM/duet_media_latency /sdcard/Pictures/duet_media_latency \
    >/dev/null 2>&1 || true
}
trap cleanup EXIT

# An emulator runs two cameras at once but does not say so. Real devices ignore
# this, because they answer the question themselves.
case "$DEVICE" in
  emulator-*) adb -s "$DEVICE" shell setprop log.tag.DuetForceDual DEBUG ;;
esac

status=0
for name in "$@"; do
  name="${name%_test}_test"
  echo "== $name on $DEVICE"
  # shellcheck disable=SC2086
  if ! flutter test "integration_test/$name.dart" -d "$DEVICE" $EXTRA; then
    status=1
    echo "FAILED: $name" >&2
  fi
done
exit "$status"
