// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Hestia",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "HestiaCore"),
        .executableTarget(name: "Hestia", dependencies: ["HestiaCore"]),
        .testTarget(name: "HestiaCoreTests", dependencies: ["HestiaCore"]),
    ]
)
