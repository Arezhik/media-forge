// swift-tools-version:5.9
import PackageDescription

// The package name is not MP4ToMKV. The Xcode product is MP4ToMKV, and a
// package with that name makes Xcode report the product as missing.
let package = Package(
    name: "MP4ToMKVKit",
    platforms: [
        .macOS(.v10_14)
    ],
    products: [
        .library(
            name: "MP4ToMKVCore",
            targets: ["MP4ToMKVCore"]
        )
    ],
    targets: [
        .target(name: "MP4ToMKVCore"),
        .testTarget(
            name: "MP4ToMKVCoreTests",
            dependencies: ["MP4ToMKVCore"],
            path: "Tests/MP4ToMKVCoreTests"
        )
    ]
)
