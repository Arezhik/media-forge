import Foundation
import MKVForgeCore
import MediaCore

/// Launch hooks for XCUITest. Active only when the process was started with
/// `--uitesting`. Settings go to an isolated defaults suite that is cleared on
/// every launch, and optional `UITEST_*` directories are applied as if the
/// person had chosen those folders. The real `UserDefaults.standard` domain is
/// never read or written in this mode.
public enum UITestingLaunch {
    static let argument = UITestLaunch.argument
    static let suiteName = "com.arezhik.MKVForge.uitesting"
    public static let mainWindowID = "mkvforge.main"
    static let sourceKey = UITestLaunch.Key.sourceDirectory
    static let outputKey = UITestLaunch.Key.outputDirectory
    static let videoKey = UITestLaunch.Key.videoDirectory
    static let audioKey = UITestLaunch.Key.audioDirectory

    public static var isActive: Bool {
        UITestLaunch.isActive
    }

    /// Isolated suite while testing, otherwise the ordinary app defaults.
    /// Computed so `UserDefaults` is not a shared stored static. The testing suite
    /// is still cleared once per process, on the first read.
    public static var defaults: UserDefaults {
        _ = resetTestingSuite
        guard isActive else { return .standard }
        guard let store = UserDefaults(suiteName: suiteName) else {
            preconditionFailure("Could not create the UI testing defaults suite \(suiteName)")
        }
        return store
    }

    static func prepare() {
        _ = defaults
    }

    /// Chosen folders for each role, already checked to be real directories.
    static func folderSeed(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        directoryExists: (String) -> Bool = AppSettings.isFolder
    ) -> [FolderRole: String] {
        guard isActive else { return [:] }
        var seed: [FolderRole: String] = [:]
        let keys: [(FolderRole, String)] = [
            (.source, sourceKey),
            (.output, outputKey),
            (.video, videoKey),
            (.audio, audioKey),
        ]
        for (role, key) in keys {
            if let url = UITestingEnvironment.directory(
                named: key,
                from: environment,
                directoryExists: directoryExists
            ) {
                seed[role] = url.path
            }
        }
        return seed
    }

    /// `Void` is Sendable, so this one-time reset is a concurrency-safe stored static.
    private static let resetTestingSuite: Void = {
        guard isActive else { return }
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }()
}
