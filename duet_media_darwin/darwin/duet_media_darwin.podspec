Pod::Spec.new do |s|
  s.name             = 'duet_media_darwin'
  # Keep in sync with ../pubspec.yaml `version`.
  s.version          = '0.14.0'
  s.summary          = 'The iOS and macOS implementation of the duet_media plugin.'
  s.homepage         = 'https://github.com/Crdzbird/duet_media'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = { 'Crdzbird' => 'luisalfonsocb83@gmail.com' }
  s.source           = { :path => '.' }
  s.source_files = [
    'duet_media_darwin/Sources/duet_media_darwin/**/*.swift',
    'duet_media_darwin/Sources/duet_media_native/**/*.{cpp,h}',
  ]
  # Makes the C core importable from Swift as `duet_media_native`.
  s.preserve_paths = 'duet_media_darwin/Sources/duet_media_native/include/module.modulemap'
  # Some of these headers are C++, so they must stay out of the umbrella header
  # that CocoaPods generates for Objective-C.
  s.project_header_files = 'duet_media_darwin/Sources/duet_media_native/**/*.h'
  # The LiteRT headers repeat file names, which CocoaPods cannot represent. The
  # compiler finds them through HEADER_SEARCH_PATHS.
  s.exclude_files = 'duet_media_darwin/Sources/duet_media_native/third_party/**/*'
  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'
  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '10.15'
  s.static_framework = true
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
    'GCC_SYMBOLS_PRIVATE_EXTERN' => 'YES',
    'OTHER_CPLUSPLUSFLAGS' => '$(inherited) -O2',
    'HEADER_SEARCH_PATHS' => [
      '"$(PODS_TARGET_SRCROOT)/duet_media_darwin/Sources/duet_media_native/include/duet_media_native"',
      '"$(PODS_TARGET_SRCROOT)/duet_media_darwin/Sources/duet_media_native/third_party/litert"',
    ].join(' '),
    'SWIFT_INCLUDE_PATHS' => '"$(PODS_TARGET_SRCROOT)/duet_media_darwin/Sources/duet_media_native/include"',
    'SWIFT_STRICT_CONCURRENCY' => 'minimal',
  }
  s.swift_version = '5.10'
end
