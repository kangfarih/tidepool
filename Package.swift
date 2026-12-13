// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tidepool",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "TidepoolCore"),
        .executableTarget(name: "Tidepool", dependencies: ["TidepoolCore"]),
    ],
    swiftLanguageModes: [.v5]
)
