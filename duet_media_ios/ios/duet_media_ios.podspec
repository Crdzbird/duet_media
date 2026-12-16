#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html
#

# --- Detection opt-in (roadmap D5) ------------------------------------
#
# Android makes the TFLite runtime a pure packaging decision: the C++
# resolves the C API with dlopen at model-load time, so depending on
# duet_media_detection adds the .so and omitting it leaves the same
# binary running without one.
#
# iOS cannot do that. TensorFlowLiteC is a STATIC framework — its symbols
# are linked into this pod's binary at build time, so there is nothing to
# resolve later and no equivalent of the dlopen seam. The choice has to
# reach the compiler, which means it has to be made here, at
# `pod install` time.
#
# CocoaPods gives one pod no way to set another pod's build settings:
# pod_target_xcconfig applies to its own target, and only
# user_target_xcconfig reaches the app target — never a sibling pod. So
# duet_media_detection cannot flip GUARD_NEST_TFLITE for us, and this
# podspec has to work out for itself whether the app wanted detection.
#
# It does that by looking for the provider package in the app's Flutter
# plugin symlinks, so the opt-in gesture stays the same on both platforms
# — one line in pubspec.yaml. __FILE__ is the path CocoaPods was given,
# which under Flutter is
#
#   <app>/ios/.symlinks/plugins/duet_media_ios/ios/duet_media_ios.podspec
#
# (verified against CocoaPods 1.16.2; note Dir.pwd is NOT the app here —
# it is this pod's own directory, fully symlink-resolved, which is why
# the path has to come from __FILE__). The layout is checked before it is
# trusted, and DUET_MEDIA_DETECTION overrides it for any consumer whose
# layout this probe cannot read.
#
# A lambda, not a `def`: CocoaPods evaluates this file inside the Pod
# module, where a bare `def` lands somewhere the file itself cannot call.
duet_media_detection_requested = lambda do
  forced = ENV['DUET_MEDIA_DETECTION']
  unless forced.nil? || forced.empty?
    next !%w[0 false no off].include?(forced.downcase)
  end

  plugins_dir = File.expand_path('../..', File.dirname(__FILE__))
  # Only trust the probe when this really is a Flutter app's plugin
  # symlink tree. Anywhere else — a direct :path pod, a bare `pod lib
  # lint` — the answer is unknowable, and silently compiling detection
  # OUT would surface as a runtime "TFLite is not linked" that looks like
  # a bug in the plugin. Default to ON there; an app that wants the
  # saving in an unusual layout sets DUET_MEDIA_DETECTION=0.
  next true unless File.basename(plugins_dir) == 'plugins' &&
                   File.basename(File.dirname(plugins_dir)) == '.symlinks'

  File.exist?(File.join(plugins_dir, 'duet_media_detection'))
end

duet_media_detection = duet_media_detection_requested.call
# Printed because the alternative is an app silently losing detection and
# only finding out at model load, on the platform where that is hardest
# to diagnose.
Pod::UI.puts "duet_media_ios: object detection " \
             "#{duet_media_detection ? 'ENABLED' : 'DISABLED'} " \
             '(duet_media_detection / $DUET_MEDIA_DETECTION)' if defined?(Pod::UI)

Pod::Spec.new do |s|
  s.name             = 'duet_media_ios'
  # Keep in sync with ../pubspec.yaml `version`.
  s.version          = '0.7.0'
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
  # Without the runtime, object_detector.cpp cannot compile — it includes
  # <TensorFlowLiteC/TensorFlowLiteC.h>. Excluding it mirrors what
  # duet_media_macos.podspec has always done; bridge.cpp's existing
  # GUARD_NEST_TFLITE fallbacks are what the detection APIs then report.
  unless duet_media_detection
    s.exclude_files = 'duet_media_ios/Sources/duet_media_native/object_detector.cpp'
  end
  # Module map that exposes the C bridge as `duet_media_native` to Swift
  # (see SWIFT_INCLUDE_PATHS below). Not a compiled source, so preserve it.
  s.preserve_paths = 'duet_media_ios/Sources/duet_media_native/include/module.modulemap'
  # Keep the C/C++ headers out of this pod's generated umbrella header:
  # detector_context.h is C++ (constexpr, <cstdint>), so letting CocoaPods
  # default them to public breaks the duet_media_ios ObjC module build.
  # Swift reaches them through the `duet_media_native` Clang module instead.
  s.project_header_files = 'duet_media_ios/Sources/duet_media_native/**/*.h'
  s.dependency 'Flutter'
  # TensorFlow Lite C API (object detection), declared only when the app
  # opted in — see the probe at the top of this file. Static framework so
  # the C symbols link directly into this pod's framework: a dynamic
  # framework cannot transitively depend on static binaries under
  # use_frameworks!.
  #
  # duet_media_detection declares the same pod at the same `~> 2.17` pin,
  # and CocoaPods resolves the two requirements to one copy. It is
  # repeated here because a target must declare a pod to receive its
  # header search paths and link flags — a sibling pod's dependency does
  # not confer them, which is the same CocoaPods rule that stops the
  # provider pod from setting GUARD_NEST_TFLITE for us.
  #
  # Pinned (roadmap P2.1): the C API and the XNNPACK symbols the detector
  # resolves are ABI-stable within a minor line, but an unpinned pod would
  # silently move under consumers. Google publishes no LiteRT CocoaPod —
  # TensorFlowLiteC remains the maintained iOS distribution, while Android
  # takes the same runtime from the LiteRT Maven artifact.
  s.dependency 'TensorFlowLiteC', '~> 2.17' if duet_media_detection
  s.static_framework = true
  s.platform = :ios, '15.0'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    # Enables the TFLite code path in the C bridge, and only when the app
    # opted in. Without it bridge.cpp compiles its "TFLite is not linked"
    # fallbacks — the configuration macOS has always shipped, so this is
    # an exercised path rather than a new one. The define keeps its
    # original GUARD_NEST_TFLITE name so the detector sources stay
    # byte-identical to their origin (guard_nest_native).
    'GCC_PREPROCESSOR_DEFINITIONS' => duet_media_detection ?
      '$(inherited) GUARD_NEST_TFLITE=1' : '$(inherited)',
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
