// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Riptide",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SharkKit", targets: ["SharkKit"]),
        .executable(name: "Riptide", targets: ["Riptide"]),
        .executable(name: "riptidectl", targets: ["riptidectl"]),
    ],
    dependencies: [
        // Signed automatic updates for apps distributed outside the App Store.
        .package(url: "https://github.com/sparkle-project/Sparkle", .upToNextMajor(from: "2.10.1")),
    ],
    targets: [
        // Protocol codec + HID transport for the Attack Shark R1. No UI dependencies.
        .target(name: "SharkKit"),
        .executableTarget(name: "Riptide", dependencies: [
            "SharkKit",
            .product(name: "Sparkle", package: "Sparkle"),
        ]),
        .executableTarget(name: "riptidectl", dependencies: ["SharkKit"]),
        .testTarget(name: "SharkKitTests", dependencies: ["SharkKit"]),
        .testTarget(name: "RiptideTests", dependencies: ["Riptide"]),
    ]
)
