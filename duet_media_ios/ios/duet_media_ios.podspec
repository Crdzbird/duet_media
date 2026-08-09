#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html
#
Pod::Spec.new do |s|
  s.name             = 'duet_media_ios'
  # Keep in sync with ../pubspec.yaml `version`.
  s.version          = '0.1.0'
  s.summary          = 'An iOS implementation of the duet_media plugin.'
  s.description      = <<-DESC
  iOS (AVFoundation) implementation of the duet_media plugin:
  AVCaptureMultiCamSession front+back capture, TFLite frame analysis, and
  CVPixelBuffer-to-JPEG frame streaming.
                       DESC
  s.homepage         = 'https://github.com/Crdzbird/duet_media'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = { 'Crdzbird' => 'luisalfonsocb83@gmail.com' }
  s.source           = { :path => '.' }
  # Swift plugin code plus the embedded C/C++ detection bridge
  # (Sources/duet_media_native), so `flutter pub add duet_media` compiles
  # everything from source — no external native pod required.
  s.source_files = [
    'duet_media_ios/Sources/duet_media_ios/**/*.swift',
    'duet_media_ios/Sources/duet_media_native/**/*.{cpp,h}',
  ]
  # Module map that exposes the C bridge as `duet_media_native` to Swift
  # (see SWIFT_INCLUDE_PATHS below). Not a compiled source, so preserve it.
  s.preserve_paths = 'duet_media_ios/Sources/duet_media_native/include/module.modulemap'
  # Keep the C/C++ headers out of this pod's generated umbrella header:
  # detector_context.h is C++ (constexpr, <cstdint>), so letting CocoaPods
  # default them to public breaks the duet_media_ios ObjC module build.
  # Swift reaches them through the `duet_media_native` Clang module instead.
  s.project_header_files = 'duet_media_ios/Sources/duet_media_native/**/*.h'
  s.dependency 'Flutter'
  # TensorFlow Lite C API (object detection). Static framework so the C
  # symbols link directly into this pod's framework: a dynamic framework
  # cannot transitively depend on static binaries under use_frameworks!.
  # Pinned (roadmap P2.1): the C API and the XNNPACK symbols the detector
  # resolves are ABI-stable within a minor line, but an unpinned pod would
  # silently move under consumers. Google publishes no LiteRT CocoaPod —
  # TensorFlowLiteC remains the maintained iOS distribution, while Android
  # takes the same runtime from the LiteRT Maven artifact.
  s.dependency 'TensorFlowLiteC', '~> 2.17'
  s.static_framework = true
  s.platform = :ios, '15.0'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    # Enables the TFLite code path in the C bridge. The define keeps its
    # original GUARD_NEST_TFLITE name so the detector sources stay
    # byte-identical to their origin (guard_nest_native).
    'GCC_PREPROCESSOR_DEFINITIONS' => '$(inherited) GUARD_NEST_TFLITE=1',
    'OTHER_CPLUSPLUSFLAGS' => '-std=c++17 -O2 -ffast-math',
    # bridge.h lives in the duet_media_native include tree, not under the
    # framework's Headers/Public — allow the umbrella to reach it, and let
    # the .cpp files resolve `#include "bridge.h"`.
    'CLANG_ALLOW_NON_MODULAR_INCLUDES_IN_FRAMEWORK_MODULES' => 'YES',
    'HEADER_SEARCH_PATHS' => '"$(PODS_TARGET_SRCROOT)/duet_media_ios/Sources/duet_media_native/include/duet_media_native"',
    # Makes `import duet_media_native` resolvable from this pod's Swift code
    # via the module.modulemap in that directory (mirrors the SwiftPM target
    # layout in duet_media_ios/Package.swift).
    'SWIFT_INCLUDE_PATHS' => '"$(PODS_TARGET_SRCROOT)/duet_media_ios/Sources/duet_media_native/include"',
    # Stay in Swift 5 language mode: the code uses DispatchQueue.main.async
    # { [weak self] ... } and ad-hoc Sendable captures all over. In Swift 6
    # mode those fail with "Sending 'self' risks causing data races" and
    # SWIFT_STRICT_CONCURRENCY is not honored — strict=complete is forced
    # by the language mode itself. Swift 5 supports every syntax the code
    # actually uses (@preconcurrency import, nonisolated(unsafe), etc.).
    'SWIFT_STRICT_CONCURRENCY' => 'minimal'
  }
  s.swift_version = '5.10'
end
