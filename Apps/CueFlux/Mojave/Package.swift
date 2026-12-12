// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CueFluxMojaveKit",
    platforms: [
        .macOS(.v10_14)
    ],
    products: [
        .library(
            name: "CueFluxMojaveCore",
            targets: ["CueFluxMojaveCore"]
        )
    ],
    targets: [
        .target(name: "CueFluxMojaveCore"),
        .testTarget(
            name: "CueFluxMojaveOriginalsTests",
            dependencies: ["CueFluxMojaveCore"],
            path: "Tests/OriginalsTests"
        ),
        .testTarget(
            name: "CueFluxMojaveCoreTests",
            dependencies: ["CueFluxMojaveCore"],
            path: "Tests/CueFluxMojaveCoreTests"
        )
    ]
)
