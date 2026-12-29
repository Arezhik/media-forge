import Foundation
import MediaCore

/// Launch hooks for XCUITest. Active only when the process was started with
/// `--uitesting`. Settings go to an isolated defaults suite that is cleared on
/// every launch. `UITEST_INPUT_DIR` is scanned as if the person had chosen it.
/// The real `UserDefaults.standard` domain is never read or written in this mode.
public enum UITestingLaunch {
    static let argument = UITestLaunch.argument
    static let suiteName = "com.arezhik.CueFlux.uitesting"
    public static let mainWindowID = "com.arezhik.CueFlux.main"
    static let inputKey = UITestLaunch.Key.inputDirectory

    public static var isActive: Bool {
        UITestLaunch.isActive
    }

    /// Isolated suite while testing, otherwise the ordinary app defaults.
    ///
    /// Computed so `UserDefaults` is not a stored static. Swift 6 rejects that
    /// as shared mutable state. The testing suite is cleared once per process,
    /// on the first read, then each read returns the same suite.
    public static var defaults: UserDefaults {
        _ = resetTestingSuite
        guard isActive else { return .standard }
        guard let store = UserDefaults(suiteName: suiteName) else {
            preconditionFailure("Could not create the UI testing defaults suite \(suiteName)")
        }
        return store
    }

    /// Clears the isolated suite once per process when UI testing is active.
    private static let resetTestingSuite: Void = {
        guard isActive else { return }
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }()

    public static func prepare() {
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

    static func directoryExists(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
