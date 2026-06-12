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
  s.license          = { :type => 'MIT', :file => '../../LICENSE' }
  s.author           = { 'Crdzbird' => 'luisalfonsocb83@gmail.com' }
  s.source           = { :path => '.' }  
  s.source_files = 'duet_media_ios/Sources/**/*.swift'
  s.dependency 'Flutter'
  s.dependency 'guard_nest_native'
  # guard_nest_native is a static framework (it links the TensorFlowLiteC
  # static binary); a dynamic framework cannot transitively depend on static
  # binaries under use_frameworks!, so this pod must be static as well.
  s.static_framework = true
  s.platform = :ios, '15.0'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'CLANG_ALLOW_NON_MODULAR_INCLUDES_IN_FRAMEWORK_MODULES' => 'YES',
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
