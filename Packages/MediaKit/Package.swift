// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "MediaKit",
    platforms: [.iOS(.v27), .macOS(.v27)],
    products: [
        .library(name: "MediaKit", targets: ["MediaKit"])
    ],
    dependencies: [
        .package(path: "../PatchNodeCore")
    ],
    targets: [
        .target(
            name: "MediaKit",
            dependencies: ["PatchNodeCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "MediaKitTests",
            dependencies: ["MediaKit", "PatchNodeCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
