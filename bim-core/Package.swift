// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BimCore",
    products: [
        .library(name: "BimEngine", targets: ["BimEngine"]),
    ],
    targets: [
        .target(
            name: "BimEngine",
            resources: [
                .copy("encoding_table.json"),
                .copy("prediction_priors.json"),
                .copy("rime-essay-LICENSE.txt"),
            ]
        ),
        .executableTarget(
            name: "BimCore",
            dependencies: ["BimEngine"]
        ),
        .testTarget(
            name: "BimCoreTests",
            dependencies: ["BimEngine"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
