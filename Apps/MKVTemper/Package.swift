// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MKVTemperKit",
    platforms: [
        .macOS(.v10_14)
    ],
    products: [
        .library(name: "MKVTemperCore", targets: ["MKVTemperCore"])
    ],
    targets: [
        .target(
            name: "MKVTemperCore",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "MKVTemperCoreTests",
            dependencies: ["MKVTemperCore"]
        )
    ]
)
