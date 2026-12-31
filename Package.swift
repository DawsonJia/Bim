// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "bim",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "BimEngine"),
        .testTarget(name: "BimEngineTests", dependencies: ["BimEngine"]),
    ]
)
