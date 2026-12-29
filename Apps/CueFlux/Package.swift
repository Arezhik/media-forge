// swift-tools-version:5.9
import PackageDescription

#if os(macOS)
let cueFluxUIProducts: [Product] = [
    .library(name: "CueFluxUI", targets: ["CueFluxUI"])
]
let cueFluxUITargets: [Target] = [
    .target(
        name: "CueFluxUI",
        dependencies: [
            "CueFluxCore",
            .product(name: "MediaCore", package: "MediaForge"),
            .product(name: "MediaUI", package: "MediaForge")
        ]
    )
]
#else
let cueFluxUIProducts: [Product] = []
let cueFluxUITargets: [Target] = []
#endif

let package = Package(
    // Not "CueFlux". That is the Xcode project's name, and the IDE drops the
    // products when the package and the project share a name and a folder.
    name: "CueFluxKit",
    platforms: [
        .macOS("15.0")
    ],
    products: [
        .library(name: "CueFluxCore", targets: ["CueFluxCore"])
    ] + cueFluxUIProducts,
    dependencies: [
        .package(path: "../../Packages/MediaForge")
    ],
    targets: [
        // Core logic only: no AppKit, SwiftUI, or Vision imports, so `swift test`
        // runs on Linux (cloud agents and the Linux CI job) as well as on a Mac.
        // CueFluxUI is the macOS-only UI library (see cueFluxUITargets).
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
    ] + cueFluxUITargets
)
