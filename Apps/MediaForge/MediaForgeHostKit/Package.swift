// swift-tools-version:5.9
import PackageDescription

let package = Package(
    // Not "MediaForge". That name is Packages/MediaForge and the Xcode
    // project's name. Sharing it with this folder makes Xcode drop products.
    name: "MediaForgeHostKit",
    platforms: [
        .macOS("15.0")
    ],
    products: [
        .library(name: "MediaForgeHostCore", targets: ["MediaForgeHostCore"])
    ],
    targets: [
        // Foundation and Observation on Linux. Toolbar icon drawing uses
        // AppKit only inside `#if canImport(AppKit)`, so `swift test` still
        // runs here. No SwiftUI or XCTest. The app target links MediaCore
        // and MediaUI itself.
        .target(name: "MediaForgeHostCore"),
        .testTarget(
            name: "MediaForgeHostCoreTests",
            dependencies: ["MediaForgeHostCore"]
        )
    ]
)
