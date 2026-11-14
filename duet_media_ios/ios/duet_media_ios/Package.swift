// swift-tools-version: 6.1
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "duet_media_ios",
    platforms: [
        .iOS("15.0"),
    ],
    products: [
        .library(name: "duet-media-ios", targets: ["duet_media_ios"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "duet_media_ios",
            dependencies: ["duet_media_native"],
            resources: [
                // TODO: If your plugin requires a privacy manifest
                // (e.g. if it uses any required reason APIs), update the PrivacyInfo.xcprivacy file
                // to describe your plugin's privacy impact, and then uncomment this line.
                // For more information, see:
                // https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
                // .process("PrivacyInfo.xcprivacy"),

                // TODO: If you have other resources that need to be bundled with your plugin, refer to
                // the following instructions to add them:
                // https://developer.apple.com/documentation/xcode/bundling-resources-with-a-swift-package
            ]
        ),
        // Embedded C/C++ detection bridge (motion / human / TFLite object
        // detection), exposed to Swift as the `duet_media_native` module via
        // include/module.modulemap.
        //
        // NOTE: the canonical build is CocoaPods (duet_media_ios.podspec),
        // which compiles object_detector.cpp against the TensorFlowLiteC pod
        // with GUARD_NEST_TFLITE=1. SwiftPM cannot express that binary pod
        // dependency, so this target excludes object_detector.cpp and builds
        // without the define — bridge.cpp then degrades gracefully
        // (detector_load_model reports "TFLite is not linked"). The example
        // app pins CocoaPods via `enable-swift-package-manager: false`.
        .target(
            name: "duet_media_native",
            exclude: [
                "object_detector.cpp"
            ],
            cxxSettings: [
                .headerSearchPath("include/duet_media_native")
            ]
        ),
    ],
    // Swift 5 language mode, as the podspec sets with swift_version 5.10.
    // Tools version 6.1 otherwise selects Swift 6 mode, whose complete
    // concurrency checking rejects the `[weak self]` main-queue hops the
    // sources use ("Sending 'self' risks causing data races").
    swiftLanguageModes: [.v5],
    cxxLanguageStandard: .cxx17
)
