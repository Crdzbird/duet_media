#!/usr/bin/env bash
# Creates a new Flutter app that uses the packages through CocoaPods, and builds
# it for iOS and macOS. The examples use Swift Package Manager, so nothing else
# compiles the podspecs. Pass a simulator id to also run the iOS app and check
# that it finds the detection runtime.
#
# Usage: tools/cocoapods_build.sh [simulator-udid]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export LANG="${LANG:-en_US.UTF-8}"

flutter create --platforms=ios,macos --project-name pods_app "$WORK/app" >/dev/null
cd "$WORK/app"
cat > pubspec.yaml <<YAML
name: pods_app
publish_to: none
environment:
  sdk: ^3.12.0
dependencies:
  duet_media:
    path: $ROOT/duet_media
  duet_media_detection:
    path: $ROOT/duet_media_detection
  flutter:
    sdk: flutter
dev_dependencies:
  flutter_test:
    sdk: flutter
  integration_test:
    sdk: flutter
flutter:
  config:
    enable-swift-package-manager: false
YAML
{
  echo "dependency_overrides:"
  for p in duet_media_android duet_media_darwin duet_media_platform_interface; do
    printf '  %s:\n    path: %s\n' "$p" "$ROOT/$p"
  done
} > pubspec_overrides.yaml
rm -rf test
cat > lib/main.dart <<'DART'
import 'package:flutter/widgets.dart';

void main() => runApp(const SizedBox());
DART
mkdir -p integration_test
cp "$ROOT/duet_media/example/integration_test/detection_capability_test.dart" integration_test/
flutter pub get >/dev/null

flutter build ios --debug --no-codesign
flutter build macos --debug
grep -q "TensorFlowLiteC" ios/Podfile.lock || { echo "FAIL: CocoaPods was not used" >&2; exit 1; }
if [ -n "${1:-}" ]; then
  flutter test integration_test/detection_capability_test.dart -d "$1"
fi
echo "OK: the CocoaPods build works"
