// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MediaForge",
    platforms: [
        .macOS("15.0")
    ],
    products: [
        .library(name: "MediaCore", targets: ["MediaCore"]),
        .library(name: "MediaUI", targets: ["MediaUI"]),
        .library(name: "MediaTesting", targets: ["MediaTesting"])
    ],
    targets: [
        // No AppKit, SwiftUI, or Vision, so Linux `swift test` builds this.
        // UITestLaunch, UITestingWindowPolicy, UITestingEnvironment,
        // RollingLogStore, DebugLog, ProgressThrottle, ExternalTool,
        // ToolCommand, FileIntake, and ETAWording live here.
        .target(name: "MediaCore"),
        // AppKit and SwiftUI stay behind `#if canImport(...)` in Sources/MediaUI.
        // Depends on MediaCore for the UI-test window policy and DebugLog.
        .target(name: "MediaUI", dependencies: ["MediaCore"]),
        // UITestFixtureBuilder, plus macOS XCUITest helpers under UITest/.
        // Those helpers are behind `#if canImport(XCTest) && os(macOS)`.
        .target(name: "MediaTesting"),
        .testTarget(name: "MediaCoreTests", dependencies: ["MediaCore"]),
        .testTarget(name: "MediaUITests", dependencies: ["MediaUI"]),
        .testTarget(name: "MediaTestingTests", dependencies: ["MediaTesting"])
    ]
)
