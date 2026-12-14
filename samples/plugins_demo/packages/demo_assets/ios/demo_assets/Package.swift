// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "demo_assets",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "demo-assets", targets: ["demo_assets"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "demo_assets",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            resources: [
                .process("Assets.xcassets")
            ]
        )
    ]
)
