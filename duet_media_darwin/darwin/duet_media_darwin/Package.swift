// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "duet_media_darwin",
    platforms: [
        .iOS("15.0"),
        .macOS("10.15"),
    ],
    products: [
        .library(name: "duet-media-darwin", targets: ["duet_media_darwin"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "duet_media_darwin",
            dependencies: [
                "duet_media_native",
                .product(name: "FlutterFramework", package: "FlutterFramework"),
            ]
        ),
        // The C++ detection core. It looks up the TensorFlow Lite functions at
        // run time, so it builds the same with and without duet_media_detection.
        .target(
            name: "duet_media_native",
            exclude: [
                "third_party/litert/LICENSE",
                "third_party/litert/README.md",
            ],
            cxxSettings: [
                .headerSearchPath("include/duet_media_native"),
                .headerSearchPath("third_party/litert"),
                .define("NDEBUG", .when(configuration: .release)),
            ]
        ),
    ],
    cxxLanguageStandard: .cxx17
)
