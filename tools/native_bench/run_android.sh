#!/usr/bin/env bash
# Runs the detector on one fixed photo on an Android device or emulator, so
# two runtimes or two versions of the native code can be compared exactly.
#
# Usage: tools/native_bench/run_android.sh [-d serial] [-l litert_version]
#                                          [-c cpp_dir] [-n runs] [-p pace_ms]
#   -l  LiteRT release to run against, default 2.4.2
#   -c  native sources to build, default this checkout
#   -p  start a frame every pace_ms, default 0: one right after the other
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEVICE="" LITERT=2.4.2 RUNS=200 PACE=0
CPP="$ROOT/duet_media_android/android/src/main/cpp"
while getopts "d:l:c:n:p:" opt; do
  case "$opt" in
    d) DEVICE="$OPTARG" ;;
    l) LITERT="$OPTARG" ;;
    c) CPP="$OPTARG" ;;
    n) RUNS="$OPTARG" ;;
    p) PACE="$OPTARG" ;;
    *) exit 2 ;;
  esac
done
DEVICE="${DEVICE:-$(adb devices | awk 'NR==2 {print $1}')}"
SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
CXX="$(ls "$SDK"/ndk/28.2.13676358/toolchains/llvm/prebuilt/*/bin/aarch64-linux-android24-clang++ | head -1)"
CACHE="${TMPDIR:-/tmp}/duet_media_native_bench"
mkdir -p "$CACHE"

fetch() { [ -s "$2" ] || curl -sfL --max-time 300 -o "$2" "$1"; }
fetch "https://storage.googleapis.com/download.tensorflow.org/models/tflite/task_library/object_detection/android/lite-model_efficientdet_lite0_detection_metadata_1.tflite" "$CACHE/model.tflite"
# NASA portrait, public domain, as distributed with scikit-image.
fetch "https://raw.githubusercontent.com/scikit-image/scikit-image/v0.24.0/skimage/data/astronaut.png" "$CACHE/photo.png"
ffmpeg -loglevel error -y -i "$CACHE/photo.png" -vf scale=640:640 \
  -pix_fmt bgra -f rawvideo "$CACHE/photo.bgra"
fetch "https://dl.google.com/android/maven2/com/google/ai/edge/litert/litert/$LITERT/litert-$LITERT.aar" "$CACHE/litert-$LITERT.aar"
rm -rf "$CACHE/lib-$LITERT"
unzip -q -o "$CACHE/litert-$LITERT.aar" 'jni/arm64-v8a/*' -d "$CACHE/lib-$LITERT"

INCLUDES=(-I"$CPP" -I"$ROOT/duet_media_android/android/src/main/cpp/third_party/litert")
"$CXX" -std=c++17 -O2 -DGUARD_NEST_TFLITE=1 "${INCLUDES[@]}" \
  "$ROOT/tools/native_bench/detector_bench.cpp" \
  "$CPP"/{bridge,motion_detector,human_detector,object_detector,tflite_runtime}.cpp \
  -static-libstdc++ -llog -o "$CACHE/detector_bench"

REMOTE="/data/local/tmp/duet_media_bench"
adb -s "$DEVICE" shell "rm -rf $REMOTE && mkdir -p $REMOTE"
adb -s "$DEVICE" push "$CACHE/detector_bench" "$CACHE/model.tflite" \
  "$CACHE/photo.bgra" "$CACHE/lib-$LITERT"/jni/arm64-v8a/*.so "$REMOTE" >/dev/null
echo "LiteRT $LITERT on $(adb -s "$DEVICE" shell getprop ro.product.model)"
for config in "0 1" "0 2" "0 3" "0 4" "3 1" "3 4"; do
  # shellcheck disable=SC2086
  set -- $config
  adb -s "$DEVICE" shell "cd $REMOTE && LD_LIBRARY_PATH=. ./detector_bench \
    model.tflite photo.bgra 640 640 $1 $2 $RUNS $PACE"
done
