import Foundation
import MediaCore

/// Launch hooks for XCUITest. Active only when the process was started with
/// `--uitesting`. Settings go to an isolated defaults suite that is cleared on
/// every launch. The real `UserDefaults.standard` domain is never read or written
/// in this mode. `--source-folder` and `--target-folder` preset both folders
/// without opening a panel.
enum UITestingLaunch {
    static let argument = UITestLaunch.argument
    static let suiteName = "com.arezhik.Recast.uitesting"
    static let mainWindowID = "recast.main"
    static let sourceFolderFlag = "--source-folder"
    static let targetFolderFlag = "--target-folder"

    static var isActive: Bool {
        UITestLaunch.isActive
    }

    static var sourceFolder: URL? {
        if let url = folderArgument(sourceFolderFlag) {
            return url
        }
        guard isActive else { return nil }
        guard let value = ProcessInfo.processInfo.environment["UITEST_SOURCE_DIR"], !value.isEmpty else {
            return nil
        }
        return URL(fileURLWithPath: value)
    }

    static var targetFolder: URL? {
        if let url = folderArgument(targetFolderFlag) {
            return url
        }
        guard isActive else { return nil }
        guard let value = ProcessInfo.processInfo.environment["UITEST_TARGET_DIR"], !value.isEmpty else {
            return nil
        }
        return URL(fileURLWithPath: value)
    }

    static let defaults: UserDefaults = {
        guard isActive else { return .standard }
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        guard let store = UserDefaults(suiteName: suiteName) else {
            preconditionFailure("Could not create the UI testing defaults suite \(suiteName)")
        }
        return store
    }()

    private static func folderArgument(_ flag: String) -> URL? {
        guard isActive else { return nil }
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: flag) else { return nil }
        let valueIndex = arguments.index(after: index)
        guard valueIndex < arguments.endIndex else { return nil }
        let value = arguments[valueIndex]
        guard !value.isEmpty, !value.hasPrefix("-") else { return nil }
        return URL(fileURLWithPath: value)
    }
}
