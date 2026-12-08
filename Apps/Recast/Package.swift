// swift-tools-version:5.9
import PackageDescription

let package = Package(
    // Not "Recast". That is the Xcode project's name, and the IDE drops
    // the products when the package and the project share a name and a folder.
    name: "RecastKit",
    platforms: [
        .macOS("15.0")
    ],
    products: [
        .library(name: "RecastCore", targets: ["RecastCore"])
    ],
    targets: [
        // Foundation only: no AppKit, SwiftUI, or XCTest, so `swift test`
        // runs on Linux. The app target links MediaCore and MediaUI itself.
        .target(name: "RecastCore"),
        .testTarget(
            name: "RecastCoreTests",
            dependencies: ["RecastCore"]
        )
    ]
)
