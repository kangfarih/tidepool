// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tidepool",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0")],
    targets: [
        .target(name: "TidepoolCore"),
        .executableTarget(name: "Tidepool", dependencies: ["TidepoolCore", .product(name: "Sparkle", package: "Sparkle")]),
        .testTarget(name: "TidepoolCoreTests", dependencies: ["TidepoolCore"]),
    ],
    swiftLanguageModes: [.v5]
)
