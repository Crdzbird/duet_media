#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html
#
Pod::Spec.new do |s|
  s.name             = 'duet_media_macos'
  # Keep in sync with ../pubspec.yaml `version`.
  s.version          = '0.8.0'
  s.summary          = 'A macOS implementation of the duet_media plugin.'
  s.description      = <<-DESC
  macOS (AVFoundation) implementation of the duet_media plugin:
  single-camera capture, motion/human frame analysis via the embedded C++
  detection bridge, and CVPixelBuffer-to-JPEG frame streaming.
                       DESC
  s.homepage         = 'https://github.com/Crdzbird/duet_media'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = { 'Crdzbird' => 'luisalfonsocb83@gmail.com' }
  s.source           = { :path => '.' }
  # Swift plugin code plus the embedded C/C++ detection bridge
  # (Classes/native), so `flutter pub add duet_media` compiles everything
  # from source — no external native pod required. object_detector.cpp is
  # NOT vendored here: TensorFlowLiteC is iOS-only, and bridge.cpp degrades
  # gracefully without GUARD_NEST_TFLITE (detector_load_model reports
  # "TFLite is not linked on this platform").
  s.source_files = [
    'Classes/**/*.swift',
    'Classes/native/**/*.{cpp,h}',
  ]
  # Module map that exposes the C bridge as `duet_media_native` to Swift
  # (see SWIFT_INCLUDE_PATHS below). Not a compiled source, so preserve it.
  s.preserve_paths = 'Classes/native/include/module.modulemap'
  # Keep the C/C++ headers out of this pod's generated umbrella header:
  # detector_context.h is C++ (constexpr, <cstdint>), so letting CocoaPods
  # default them to public breaks the duet_media_macos ObjC module build.
  # Swift reaches them through the `duet_media_native` Clang module instead.
  s.project_header_files = 'Classes/native/**/*.h'
  s.dependency 'FlutterMacOS'
  s.platform = :osx, '10.15'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    # NOTE: no GUARD_NEST_TFLITE here — TFLite object detection is iOS-only.
    'OTHER_CPLUSPLUSFLAGS' => '-std=c++17 -O2 -ffast-math',
    # bridge.h lives in the duet_media_native include tree, not under the
    # framework's Headers/Public — allow the umbrella to reach it, and let
    # the .cpp files resolve `#include "bridge.h"`.
    'CLANG_ALLOW_NON_MODULAR_INCLUDES_IN_FRAMEWORK_MODULES' => 'YES',
    'HEADER_SEARCH_PATHS' => '"$(PODS_TARGET_SRCROOT)/Classes/native/include/duet_media_native"',
    # Makes `import duet_media_native` resolvable from this pod's Swift code
    # via the module.modulemap in that directory (mirrors the layout of
    # duet_media_ios).
    'SWIFT_INCLUDE_PATHS' => '"$(PODS_TARGET_SRCROOT)/Classes/native/include"',
    # Stay in Swift 5 language mode: the code uses DispatchQueue.main.async
    # { [weak self] ... } and ad-hoc Sendable captures all over — the same
    # concurrency posture as duet_media_ios.
    'SWIFT_STRICT_CONCURRENCY' => 'minimal'
  }
  s.swift_version = '5.10'
end
