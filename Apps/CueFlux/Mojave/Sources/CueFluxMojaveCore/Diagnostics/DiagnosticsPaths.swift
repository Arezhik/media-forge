import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Where this run's diagnostics files live (next to the debug log).
public struct DiagnosticsPaths: Equatable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// Present while the app runs; removed on a clean quit.
    public var marker: URL { return folder.appendingPathComponent("running.json") }
    public var crash: URL { return folder.appendingPathComponent("crash-breadcrumb.txt") }
    public var hang: URL { return folder.appendingPathComponent("hang-marker.txt") }
    /// Leftovers from an abnormal exit move here at the next launch.
    public var lastRun: URL { return folder.appendingPathComponent("previous-run", isDirectory: true) }

    /// The account home from the user database. In the sandbox NSHomeDirectory() is the container.
    public static func realHome() -> String {
        guard let record = getpwuid(getuid()), let raw = record.pointee.pw_dir else {
            return NSHomeDirectory()
        }
        let home = String(cString: raw)
        return home.isEmpty ? NSHomeDirectory() : home
    }
}
