# Sourced after fixtures.sh. apple_objects macos|simulator compiles the C++ core
# and the duet_media_detection plugin into $OBJ and sets:
#   TARGET  the compiler flags of the platform
#   LINK    the linker flags of the LiteRT build that Swift Package Manager uses

NATIVE="$ROOT/duet_media_darwin/darwin/duet_media_darwin/Sources/duet_media_native"
DETECTION="$ROOT/duet_media_detection/darwin/duet_media_detection"

# Unpacks one binary target of Package.swift after checking its checksum.
framework() {
  local url sum
  url="$(sed -n "s/.*url: \"\(.*\/$1.xcframework.zip\)\".*/\1/p" "$DETECTION/Package.swift")"
  sum="$(grep -A1 "/$1.xcframework.zip" "$DETECTION/Package.swift" |
    sed -n 's/.*checksum: "\(.*\)".*/\1/p')"
  fetch "$url" "$CACHE/$sum.zip"
  echo "$sum  $CACHE/$sum.zip" | shasum -a 256 -c - >/dev/null
  [ -d "$CACHE/$sum" ] || unzip -q "$CACHE/$sum.zip" -d "$CACHE/$sum"
  FRAMEWORK="$CACHE/$sum/$1.xcframework"
}

apple_objects() {
  local arch dir stub module
  arch="$(uname -m)"
  if [ "$1" = macos ]; then
    framework CLiteRT_mac
    dir="$FRAMEWORK/macos-arm64_x86_64"
    TARGET=(-target "$arch-apple-macosx12.0" -isysroot "$(xcrun --sdk macosx --show-sdk-path)")
    LINK=(-L"$dir" -lCLiteRT_mac -Xlinker -rpath -Xlinker "$dir")
    module=FlutterMacOS
  else
    framework CLiteRT
    dir="$FRAMEWORK/ios-arm64-simulator"
    TARGET=(-target arm64-apple-ios15.0-simulator -isysroot "$(xcrun --sdk iphonesimulator --show-sdk-path)")
    LINK=(-F"$dir" -framework CLiteRT -Xlinker -rpath -Xlinker "$dir")
    module=Flutter
  fi
  OBJ="$CACHE/obj-$1"
  rm -rf "$OBJ"
  # The plugin header imports Flutter only for its registration protocol.
  stub="$OBJ/stub/$module"
  mkdir -p "$stub"
  printf '%s\n' '#import <Foundation/Foundation.h>' \
    '@protocol FlutterPluginRegistrar <NSObject>' '@end' \
    '@protocol FlutterPlugin <NSObject>' '@end' >"$stub/$module.h"
  clang -O2 "${TARGET[@]}" -fobjc-arc -I"$OBJ/stub" \
    -c "$DETECTION/Sources/duet_media_detection/DuetMediaDetectionPlugin.m" \
    -o "$OBJ/detection_plugin.o"
  local file
  for file in "$NATIVE"/*.cpp; do
    clang++ -O2 "${TARGET[@]}" -std=c++17 -I"$NATIVE/include/duet_media_native" \
      -isystem "$NATIVE/third_party/litert" \
      -c "$file" -o "$OBJ/$(basename "$file" .cpp).o"
  done
}
