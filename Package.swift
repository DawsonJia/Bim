// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "bim",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "BimEngine"),
        .executableTarget(
            name: "bim",
            dependencies: ["BimEngine"],
            path: "Sources/Bim",
            swiftSettings: [
                // InputMethodKit calls in on the main thread through unannotated Objective-C API.
                .defaultIsolation(MainActor.self),
                .swiftLanguageMode(.v5),
            ]
        ),
        .testTarget(name: "BimEngineTests", dependencies: ["BimEngine"]),
        .testTarget(
            name: "BimTests",
            dependencies: ["bim"],
            swiftSettings: [.defaultIsolation(MainActor.self), .swiftLanguageMode(.v5)]
        ),
    ]
)
