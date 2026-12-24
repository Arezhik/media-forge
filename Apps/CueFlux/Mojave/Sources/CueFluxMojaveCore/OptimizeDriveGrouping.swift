import Foundation

/// Groups optimize-sheet files so each drive is measured once.
///
/// External and network disks live under `/Volumes/<name>`. Every other path
/// shares the startup disk. The sheet uses this key before the free-space and
/// trash snapshot, which is too slow to repeat for every checked file.
public enum OptimizeDriveGrouping {
    public static func key(forPath path: String) -> String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        if parts.count >= 2, parts[0] == "Volumes" {
            return "/Volumes/\(parts[1])"
        }
        return "/"
    }

    /// Calls `drive` the first time a volume key is seen. Later files on that volume reuse it.
    public static func snapshot<T>(
        for url: URL,
        cache: inout [String: T],
        drive: (URL) -> T
    ) -> T {
        let key = key(forPath: url.path)
        if let cached = cache[key] {
            return cached
        }
        let value = drive(url)
        cache[key] = value
        return value
    }
}
