// swift-tools-version:5.9
import PackageDescription

#if os(macOS)
let mp4SubRipUIProducts: [Product] = [
    .library(name: "MP4SubRipUI", targets: ["MP4SubRipUI"])
]
let mp4SubRipUITargets: [Target] = [
    .target(
        name: "MP4SubRipUI",
        dependencies: [
            "MP4SubRipCore",
            .product(name: "MediaCore", package: "MediaForge"),
            .product(name: "MediaUI", package: "MediaForge")
        ]
    )
]
#else
let mp4SubRipUIProducts: [Product] = []
let mp4SubRipUITargets: [Target] = []
#endif

let package = Package(
    // Not "MP4SubRip". That is the Xcode project's name, and the IDE drops the
    // products when the package and the project share a name and a folder.
    name: "MP4SubRipKit",
    platforms: [
        .macOS("15.0")
    ],
    products: [
        .library(name: "MP4SubRipCore", targets: ["MP4SubRipCore"]),
        // Product name stays mp4subgen. The target is mp4subgenCLI so it cannot
        // collide with a library named MP4SubGen on a case-insensitive volume.
        .executable(name: "mp4subgen", targets: ["mp4subgenCLI"])
    ] + mp4SubRipUIProducts,
    dependencies: [
        .package(path: "../../Packages/MediaForge")
    ],
    targets: [
        // Core logic only: no AppKit, SwiftUI, or Vision imports, so `swift test`
        // runs on Linux (cloud agents and the Linux CI job) as well as on a Mac.
        .target(
            name: "MP4SubRipCore",
            dependencies: [
                .product(name: "MediaCore", package: "MediaForge")
            ]
        ),
        .executableTarget(
            name: "mp4subgenCLI",
            dependencies: ["MP4SubRipCore"],
            path: "Sources/mp4subgenCLI"
        ),
        .testTarget(
            name: "MP4SubRipCoreTests",
            dependencies: [
                "MP4SubRipCore",
                .product(name: "MediaCore", package: "MediaForge")
            ]
        )
    ] + mp4SubRipUITargets
)
