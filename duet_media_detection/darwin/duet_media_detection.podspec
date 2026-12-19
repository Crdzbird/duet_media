Pod::Spec.new do |s|
  s.name             = 'duet_media_detection'
  # Keep in sync with ../pubspec.yaml `version`.
  s.version          = '0.15.0'
  s.summary          = 'Adds the on-device detection runtime to duet_media.'
  s.homepage         = 'https://github.com/Crdzbird/duet_media'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = { 'Crdzbird' => 'luisalfonsocb83@gmail.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'duet_media_detection/Sources/duet_media_detection/**/*.{h,m}'
  s.public_header_files = 'duet_media_detection/Sources/duet_media_detection/include/**/*.h'
  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'
  # The newest release that Google publishes as a pod. Swift Package Manager
  # gets a newer one, and one for macOS, see duet_media_detection/Package.swift.
  s.ios.dependency 'TensorFlowLiteC', '~> 2.17'
  # TensorFlowLiteC is static, and a dynamic framework cannot depend on it.
  s.static_framework = true
  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '10.15'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
