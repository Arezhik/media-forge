import Foundation

/// Shared XCUITest launch flag and the `UITEST_*` environment key names.
///
/// Each app keeps its own defaults suite and fixture seeding. `UITestingLaunch.isActive`
/// forwards here so `--uitesting` means the same thing in every app.
public enum UITestLaunch: Sendable {
    /// Process argument the UI-test schemes pass. Do not pair it with
    /// `-ApplePersistenceIgnoreState`.
    public static let argument = "--uitesting"

    public static func isActive(arguments: [String]) -> Bool {
        arguments.contains(argument)
    }

    /// This process was started with `--uitesting`.
    public static var isActive: Bool {
        isActive(arguments: CommandLine.arguments)
    }

    /// `UITEST_*` keys shared by the four apps. Apps still choose which ones they seed.
    public enum Key {
        public static let inputDirectory = "UITEST_INPUT_DIR"
        public static let outputDirectory = "UITEST_OUTPUT_DIR"
        public static let sourceDirectory = "UITEST_SOURCE_DIR"
        public static let videoDirectory = "UITEST_VIDEO_DIR"
        public static let audioDirectory = "UITEST_AUDIO_DIR"
    }
}
