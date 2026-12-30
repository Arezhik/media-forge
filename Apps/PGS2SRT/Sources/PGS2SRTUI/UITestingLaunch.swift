import Foundation
import MediaCore
import PGSCore

/// Launch hooks for XCUITest. Active only when the process was started with
/// `--uitesting`. Settings go to an isolated defaults suite that is cleared on
/// every launch, and optional `UITEST_*` directories are applied as if the
/// person had opened or chosen them. The real `UserDefaults.standard` domain
/// is never read or written in this mode.
public enum UITestingLaunch {
    public static let argument = UITestLaunch.argument
    public static let suiteName = "com.pgs2srt.PGS2SRT.uitesting"
    public static let mainWindowID = "pgs2srt.queue"
    public static let inputKey = UITestLaunch.Key.inputDirectory
    public static let outputKey = UITestLaunch.Key.outputDirectory
    /// Newline-separated file paths added as a drop, not as a folder search.
    public static let extraPathsKey = "UITEST_EXTRA_PATHS"

    public static var isActive: Bool {
        UITestLaunch.isActive
    }

    /// Isolated suite while testing, otherwise the ordinary app defaults.
    @MainActor
    public static let defaults: UserDefaults = makeDefaults()

    @MainActor
    public static func prepare() {
        _ = defaults
    }

    public static func inputDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        directoryExists: @escaping @Sendable (String) -> Bool = { Self.directoryExists($0) }
    ) -> URL? {
        guard isActive else { return nil }
        return UITestingEnvironment.directory(
            named: inputKey,
            from: environment,
            directoryExists: directoryExists
        )
    }

    public static func outputDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        directoryExists: @escaping @Sendable (String) -> Bool = { Self.directoryExists($0) }
    ) -> URL? {
        guard isActive else { return nil }
        return UITestingEnvironment.directory(
            named: outputKey,
            from: environment,
            directoryExists: directoryExists
        )
    }

    /// Loose files for a UI test drop. Empty unless `--uitesting` is set.
    public static func extraPaths(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String] {
        guard isActive else { return [] }
        let raw = environment[extraPathsKey] ?? ""
        return raw.split(whereSeparator: \.isNewline).map(String.init).filter { path in
            FileManager.default.fileExists(atPath: path)
        }
    }

    public nonisolated static func directoryExists(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private static func makeDefaults() -> UserDefaults {
        guard isActive else { return .standard }
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        guard let store = UserDefaults(suiteName: suiteName) else {
            preconditionFailure("Could not create the UI testing defaults suite \(suiteName)")
        }
        return store
    }
}
