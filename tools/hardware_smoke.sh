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

APP_ID=com.example.verygoodcore.example
# The test has no UI to answer permission prompts, and the tooling's
# (re)install drops previously granted runtime permissions — so grant
# in a loop while the test runs: the grant lands the moment the fresh
# install appears, before the test body opens the camera.
(
  while true; do
    adb -s "$DEVICE" shell pm grant "$APP_ID" android.permission.CAMERA \
      >/dev/null 2>&1 || true
    adb -s "$DEVICE" shell pm grant "$APP_ID" android.permission.RECORD_AUDIO \
      >/dev/null 2>&1 || true
    sleep 2
  done
) &
GRANTER=$!
trap 'kill "$GRANTER" 2>/dev/null || true' EXIT

flutter test integration_test/hardware_smoke_test.dart -d "$DEVICE"
