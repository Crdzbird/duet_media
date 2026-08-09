#!/usr/bin/env bash
# Hardware CI smoke (roadmap F4.5): runs the integration test on a real
# Android device. Usage: tools/hardware_smoke.sh [device-serial]
#
# Cloud alternative (Firebase Test Lab): build the instrumentation pair
# per https://docs.flutter.dev/testing/integration-tests#test-lab and
#   gcloud firebase test android run \
#     --app <app-apk> --test <androidTest-apk> --type instrumentation
set -euo pipefail
cd "$(dirname "$0")/../duet_media/example"

DEVICE="${1:-$(adb devices | awk 'NR==2 {print $1}')}"
if [ -z "$DEVICE" ]; then
  echo "no device connected" >&2
  exit 1
fi
echo "device: $DEVICE"

APP_ID=com.example.duet_media.example

# The device must be awake AND unlocked. Android's CameraService
# restricts camera access for apps behind the lockscreen: the session
# configures, "previewing" is emitted, and the camera is evicted a
# moment later — which surfaces as a baffling "Camera not ready" at the
# first capture rather than anything about the lock. Check it up front.
adb -s "$DEVICE" shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
adb -s "$DEVICE" shell wm dismiss-keyguard >/dev/null 2>&1 || true
sleep 1
if adb -s "$DEVICE" shell dumpsys window 2>/dev/null |
    grep -q "mDreamingLockscreen=true"; then
  echo "error: device is locked — unlock it (a secure keyguard needs the" >&2
  echo "       real credential; adb cannot dismiss it) and re-run." >&2
  exit 1
fi

# The test has no UI to answer permission prompts, and `flutter test`
# UNINSTALLS before it installs — which drops every runtime grant, so
# pre-granting cannot work. Grant in a loop while the test runs: the
# grant has to land between the fresh install and the test body opening
# the camera. Poll fast — a `pm grant` against a missing package fails
# instantly and costs nothing, while at a 2 s cadence the grant loses
# that race often enough to fail the run.
(
  while true; do
    adb -s "$DEVICE" shell pm grant "$APP_ID" android.permission.CAMERA \
      >/dev/null 2>&1 || true
    adb -s "$DEVICE" shell pm grant "$APP_ID" android.permission.RECORD_AUDIO \
      >/dev/null 2>&1 || true
    sleep 0.2
  done
) &
GRANTER=$!
trap 'kill "$GRANTER" 2>/dev/null || true' EXIT

flutter test integration_test/hardware_smoke_test.dart -d "$DEVICE"
