// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "duet_media_detection",
    // The macOS runtime needs macOS 12.
    platforms: [.iOS("15.0"), .macOS("12.0")],
    products: [
        .library(name: "duet-media-detection", targets: ["duet_media_detection"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "duet_media_detection",
            dependencies: [
                .target(name: "CLiteRT", condition: .when(platforms: [.iOS])),
                .target(name: "CLiteRT_mac", condition: .when(platforms: [.macOS])),
                .product(name: "FlutterFramework", package: "FlutterFramework"),
            ],
            cSettings: [.headerSearchPath("include/duet_media_detection")]
        ),
        // LiteRT, published by Google with each release, with the same TensorFlow
        // Lite C API that Android uses. The checksum is the one GitHub shows.
        .binaryTarget(
            name: "CLiteRT",
            url: "https://github.com/google-ai-edge/LiteRT/releases/download/v2.4.1/CLiteRT.xcframework.zip",
            checksum: "e75ec6718f308ee131186f00bcf40d88e9d95d8926f9d9f52fa6edc9d9f43c68"
        ),
        .binaryTarget(
            name: "CLiteRT_mac",
            url: "https://github.com/google-ai-edge/LiteRT/releases/download/v2.4.1/CLiteRT_mac.xcframework.zip",
            checksum: "26a209429985671d3ba2804261e38ce7d3ed83354d87de3b33472c10ca71aea2"
        ),
    ]
)
