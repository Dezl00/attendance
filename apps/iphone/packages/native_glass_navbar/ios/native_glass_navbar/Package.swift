// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "native_glass_navbar",
    platforms: [
        // The app's deployment target is iOS 15.0 and the glass
        // controls use UIButton.Configuration (iOS 15+); declaring
        // 13.0 here made Swift reject those APIs at compile time.
        .iOS("15.0")
    ],
    products: [
        .library(name: "native-glass-navbar", targets: ["native_glass_navbar"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "native_glass_navbar",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            resources: [
                .process("PrivacyInfo.xcprivacy")
            ]
        )
    ]
)
