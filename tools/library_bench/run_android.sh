#!/usr/bin/env bash
# Compares duet_media with its old version and with other camera libraries.
# Builds one small release app per library, runs them one after the other on one
# device and prints the medians.
#
# Usage: tools/library_bench/run_android.sh [-d serial] [-r repeats]
#                                           [-o old_checkout] [library...]
#   -o  a checkout of an older duet_media, to add as duet_media_old
#   library  duet_media duet_media_old camera camerawesome multicamera,
#            default: all
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
DEVICE="" REPEATS=1 OLD=""
while getopts "d:r:o:" opt; do
  case "$opt" in
    d) DEVICE="$OPTARG" ;;
    r) REPEATS="$OPTARG" ;;
    o) OLD="$(cd "$OPTARG" && pwd)" ;;
    *) exit 2 ;;
  esac
done
shift $((OPTIND - 1))
DEVICE="${DEVICE:-$(adb devices | awk 'NR==2 {print $1}')}"
[ -n "$DEVICE" ] || { echo "no device connected" >&2; exit 1; }
LIBRARIES=("$@")
[ $# -gt 0 ] || LIBRARIES=(duet_media duet_media_old camera camerawesome multicamera)

WORK="$(mktemp -d "${TMPDIR:-/tmp}/duet_media_library_bench.XXXXXX")"
LOGS="$WORK/logs"
APP_ID=com.example.library_bench
mkdir -p "$LOGS"
echo "logs: $LOGS" >&2

duet_overrides() {
  echo "dependency_overrides:"
  for package in "$1"/duet_media*/; do
    echo "  $(basename "$package"):"
    echo "    path: $package"
  done
}

create_app() {
  local library="$1" app="$2" adapter="$1"
  flutter create --empty --platforms android --org com.example \
    --project-name library_bench "$app" >/dev/null || return 1
  rm -f "${app:?}/lib/main.dart"
  cp "$HERE"/lib/*.dart "$app/lib/"
  case "$library" in
    duet_media) duet_overrides "$ROOT" >"$app/pubspec_overrides.yaml" ;;
    duet_media_old)
      [ -n "$OLD" ] || { echo "duet_media_old needs -o" >&2; return 1; }
      duet_overrides "$OLD" >"$app/pubspec_overrides.yaml"
      adapter=duet_media
      ;;
  esac
  cp "$HERE/adapters/$adapter.dart" "$app/lib/adapter.dart"
  perl -pi -e 's/minSdk = .*/minSdk = 26/' "$app/android/app/build.gradle.kts"
  perl -0pi -e 's/(<manifest[^>]*>)/$1\n    <uses-permission android:name="android.permission.CAMERA" \/>\n    <uses-permission android:name="android.permission.RECORD_AUDIO" \/>/' \
    "$app/android/app/src/main/AndroidManifest.xml"
  if [ "$library" = multicamera ]; then
    cat >>"$app/android/app/build.gradle.kts" <<'GRADLE'

android.buildTypes.getByName("release") {
    isMinifyEnabled = false
    isShrinkResources = false
}
GRADLE
  fi
  (cd "$app" && flutter pub add "$adapter")
}

build_app() {
  create_app "$1" "$2" >"$LOGS/$1.build" 2>&1 &&
    (cd "$2" && flutter build apk --release --target-platform android-arm64) \
      >>"$LOGS/$1.build" 2>&1
}

run_app() {
  local library="$1" log="$LOGS/$1.run" file
  adb -s "$DEVICE" install -r -g "$WORK/$library.apk" >/dev/null || return 1
  adb -s "$DEVICE" logcat -c
  adb -s "$DEVICE" shell am start -W -n "$APP_ID/.MainActivity" >/dev/null
  for _ in $(seq 1 120); do
    sleep 3
    adb -s "$DEVICE" logcat -d -s flutter:I >"$log.now"
    grep -qE 'BENCH\|(done|failed)\|' "$log.now" && break
    if ! adb -s "$DEVICE" shell pidof "$APP_ID" >/dev/null; then
      echo "  $library crashed" >&2
      break
    fi
  done
  cat "$log.now" >>"$log"
  grep -E 'BENCH\|failed' "$log.now" >&2
  file="$(sed -n 's/.*BENCH_FILE|//p' "$log.now" | tail -1 | tr -d '\r')"
  [ -z "$file" ] || echo "$library $file" >>"$LOGS/files"
  adb -s "$DEVICE" shell am force-stop "$APP_ID"
  adb -s "$DEVICE" uninstall "$APP_ID" >/dev/null
}

BUILT=()
for library in "${LIBRARIES[@]}"; do
  echo "building $library" >&2
  if build_app "$library" "$WORK/app-$library"; then
    cp "$WORK/app-$library/build/app/outputs/flutter-apk/app-release.apk" \
      "$WORK/$library.apk"
    wc -c <"$WORK/$library.apk" >"$LOGS/$library.size"
    BUILT+=("$library")
  else
    echo "  does not build, see $LOGS/$library.build" >&2
  fi
  rm -rf "${WORK:?}/app-${library:?}"
done
for repeat in $(seq 1 "$REPEATS"); do
  for library in "${BUILT[@]}"; do
    echo "run $repeat of $library" >&2
    run_app "$library"
  done
done
python3 "$HERE/summary.py" "$LOGS" "${BUILT[@]}"
