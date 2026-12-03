// swift-tools-version:5.9
import PackageDescription

#if os(macOS)
// AppKit forwarding tests. Linux CI never builds this target.
let reviewDelegateProxyTargets: [Target] = [
    .target(
        name: "ReviewDelegateProxy",
        path: "App/ReviewDelegateProxy",
        publicHeadersPath: "include",
        linkerSettings: [
            .linkedFramework("AppKit")
        ]
    ),
    .testTarget(
        name: "ReviewDelegateProxyTests",
        dependencies: ["ReviewDelegateProxy"],
        path: "App/ReviewDelegateProxyTests"
    )
]
#else
let reviewDelegateProxyTargets: [Target] = []
#endif

let package = Package(
    // Not "PGS2SRT". That is the Xcode project's name, and the IDE drops the
    // products when the package and the project share a name and a folder.
    name: "PGS2SRTKit",
    platforms: [
        .macOS("15.0")
    ],
    products: [
        .library(name: "PGSCore", targets: ["PGSCore"]),
        .library(name: "PGSGen", targets: ["PGSGen"]),
        .library(name: "VisionOCR", targets: ["VisionOCR"]),
        .executable(name: "pgsdump", targets: ["pgsdump"]),
        .executable(name: "pgs2srt", targets: ["pgs2srt"]),
        .executable(name: "pgsgen", targets: ["pgsgenCLI"])
    ],
    dependencies: [
        .package(path: "../../Packages/MediaForge")
    ],
    targets: [
        .systemLibrary(
            name: "CZLib",
            path: "Sources/CZLib"
        ),
        .target(
            name: "PGSCore",
            dependencies: [
                "CZLib",
                .product(name: "MediaCore", package: "MediaForge")
            ]
        ),
        .target(
            name: "VisionOCR",
            dependencies: [
                "PGSCore",
                .product(name: "MediaCore", package: "MediaForge")
            ]
        ),
        .target(
            name: "PGSGen",
            dependencies: ["PGSCore"],
            exclude: ["OFL.txt"]
        ),
        .executableTarget(name: "pgsdump", dependencies: ["PGSCore"]),
        // Target name pgsgen collides with library PGSGen in .build/ on a
        // case-insensitive volume. The product stays pgsgen.
        .executableTarget(
            name: "pgsgenCLI",
            dependencies: ["PGSGen"],
            path: "Sources/pgsgenCLI"
        ),
        .executableTarget(
            name: "pgs2srt",
            dependencies: [
                "PGSCore",
                "VisionOCR",
                .product(name: "MediaCore", package: "MediaForge")
            ]
        ),
        .testTarget(
            name: "PGSCoreTests",
            dependencies: [
                "PGSCore",
                "VisionOCR",
                .product(name: "MediaCore", package: "MediaForge")
            ],
            exclude: ["Fixtures/mkv"]
        ),
        .testTarget(
            name: "PGSGenTests",
            dependencies: [
                "PGSGen",
                "PGSCore",
                "VisionOCR"
            ]
        )
    ] + reviewDelegateProxyTargets
)
