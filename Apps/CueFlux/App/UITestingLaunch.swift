import Foundation
import MediaCore

/// Launch hooks for XCUITest. Active only when the process was started with
/// `--uitesting`. Settings go to an isolated defaults suite that is cleared on
/// every launch. `UITEST_INPUT_DIR` is scanned as if the person had chosen it.
/// The real `UserDefaults.standard` domain is never read or written in this mode.
enum UITestingLaunch {
    static let argument = UITestLaunch.argument
    static let suiteName = "com.arezhik.CueFlux.uitesting"
    static let mainWindowID = "com.arezhik.CueFlux.main"
    static let inputKey = UITestLaunch.Key.inputDirectory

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
