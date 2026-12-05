import Foundation
import MediaCore
import PGSCore

/// Launch hooks for XCUITest. Active only when the process was started with
/// `--uitesting`. Settings go to an isolated defaults suite that is cleared on
/// every launch, and optional `UITEST_*` directories are applied as if the
/// person had opened or chosen them. The real `UserDefaults.standard` domain
/// is never read or written in this mode.
enum UITestingLaunch {
    static let argument = UITestLaunch.argument
    static let suiteName = "com.pgs2srt.PGS2SRT.uitesting"
    static let mainWindowID = "pgs2srt.queue"
    static let inputKey = UITestLaunch.Key.inputDirectory
    static let outputKey = UITestLaunch.Key.outputDirectory
    /// Newline-separated file paths added as a drop, not as a folder search.
    static let extraPathsKey = "UITEST_EXTRA_PATHS"

    static var isActive: Bool {
        UITestLaunch.isActive
    }

    /// Isolated suite while testing, otherwise the ordinary app defaults.
    static let defaults: UserDefaults = makeDefaults()

    static func prepare() {
        _ = defaults
    }

    static func inputDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        directoryExists: (String) -> Bool = directoryExists
    ) -> URL? {
        guard isActive else { return nil }
        return UITestingEnvironment.directory(
            named: inputKey,
            from: environment,
            directoryExists: directoryExists
        )
    }

    static func outputDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        directoryExists: (String) -> Bool = directoryExists
    ) -> URL? {
        guard isActive else { return nil }
        return UITestingEnvironment.directory(
            named: outputKey,
            from: environment,
            directoryExists: directoryExists
        )
    }

    /// Loose files for a UI test drop. Empty unless `--uitesting` is set.
    static func extraPaths(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String] {
        guard isActive else { return [] }
        let raw = environment[extraPathsKey] ?? ""
        return raw.split(whereSeparator: \.isNewline).map(String.init).filter { path in
            FileManager.default.fileExists(atPath: path)
        }
    }

    static func directoryExists(_ path: String) -> Bool {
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
