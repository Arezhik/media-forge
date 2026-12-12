import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// The account's real home folder. In a sandbox `NSHomeDirectory()` is the container,
/// so log redaction uses this path instead (the container sits inside it).
public enum RealHome {
    public static func path() -> String {
        if let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir {
            let path = String(cString: dir)
            if !path.isEmpty { return path }
        }
        return NSHomeDirectory()
    }
}
