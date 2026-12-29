// swift-tools-version:5.9
import PackageDescription

// MKVForgeUI is macOS-only (SwiftUI / AppKit). Linux `swift build` and `swift test`
// keep building MKVForgeCore alone. Same shape as PGS2SRT's ReviewDelegateProxy.
#if os(macOS)
let mkvForgeUIProducts: [Product] = [
    .library(name: "MKVForgeUI", targets: ["MKVForgeUI"])
]
let mkvForgeUITargets: [Target] = [
    .target(
        name: "MKVForgeUI",
        dependencies: [
            "MKVForgeCore",
            .product(name: "MediaCore", package: "MediaForge"),
            .product(name: "MediaUI", package: "MediaForge")
        ]
    )
]
#else
let mkvForgeUIProducts: [Product] = []
let mkvForgeUITargets: [Target] = []
#endif

let package = Package(
    // Not "MKVForge". That is the Xcode project's name, and the IDE drops the
    // products when the package and the project share a name and a folder.
    name: "MKVForgeKit",
    platforms: [
        .macOS("15.0")
    ],
    products: [
        .library(name: "MKVForgeCore", targets: ["MKVForgeCore"])
    ] + mkvForgeUIProducts,
    dependencies: [
        .package(path: "../../Packages/MediaForge")
    ],
    targets: [
        // Core logic only: no AppKit, SwiftUI, or Vision imports, so `swift test`
        // runs on Linux (cloud agents and the Linux CI job) as well as on a Mac.
        .target(
            name: "MKVForgeCore",
            dependencies: [
                .product(name: "MediaCore", package: "MediaForge")
            ]
        ),
        .testTarget(
            name: "MKVForgeCoreTests",
            dependencies: [
                "MKVForgeCore",
                .product(name: "MediaCore", package: "MediaForge")
            ]
        )
    ] + mkvForgeUITargets
)
