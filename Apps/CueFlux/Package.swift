// swift-tools-version:5.9
import PackageDescription

let package = Package(
    // Not "CueFlux". That is the Xcode project's name, and the IDE drops the
    // products when the package and the project share a name and a folder.
    name: "CueFluxKit",
    platforms: [
        .macOS("15.0")
    ],
    products: [
        .library(name: "CueFluxCore", targets: ["CueFluxCore"])
    ],
    dependencies: [
        .package(path: "../../Packages/MediaForge")
    ],
    targets: [
        // Core logic only: no AppKit, SwiftUI, or Vision imports, so `swift test`
        // runs on Linux (cloud agents and the Linux CI job) as well as on a Mac.
        .target(
            name: "CueFluxCore",
            dependencies: [
                .product(name: "MediaCore", package: "MediaForge")
            ]
        ),
        .testTarget(
            name: "CueFluxCoreTests",
            dependencies: [
                "CueFluxCore",
                .product(name: "MediaCore", package: "MediaForge")
            ]
        )
    ]
)
