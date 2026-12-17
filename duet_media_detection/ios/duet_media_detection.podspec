#
# Provider pod (roadmap Part 3 / D5). Contains no plugin logic and no
# native sources of its own beyond a no-op registrar. Its job is the
# TensorFlowLiteC dependency below, and being present in the app's
# ios/.symlinks/plugins/ so duet_media_ios.podspec can see that this app
# opted into detection.
#
Pod::Spec.new do |s|
  s.name             = 'duet_media_detection'
  # Keep in sync with ../pubspec.yaml `version`.
  s.version          = '0.10.0'
  s.summary          = 'Adds the on-device detection runtime to duet_media.'
  s.description      = <<-DESC
  Carries the TensorFlow Lite runtime for apps that use duet_media's
  object detection. Depending on this package is the opt-in; omitting it
  leaves the runtime out of the build.
                       DESC
  s.homepage         = 'https://github.com/Crdzbird/duet_media'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = { 'Crdzbird' => 'luisalfonsocb83@gmail.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*.swift'
  s.dependency 'Flutter'
  # The runtime. Same pin as duet_media_ios used to carry — the headers
  # the detector compiles against and the symbols it links must come from
  # the same release line.
  s.dependency 'TensorFlowLiteC', '~> 2.17'
  # TensorFlowLiteC is a static framework; a dynamic framework cannot
  # transitively depend on a static binary under use_frameworks!.
  s.static_framework = true
  s.platform = :ios, '15.0'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'SWIFT_STRICT_CONCURRENCY' => 'minimal'
  }
  s.swift_version = '5.10'
end
