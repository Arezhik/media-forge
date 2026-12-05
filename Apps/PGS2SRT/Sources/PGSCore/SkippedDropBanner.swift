import Foundation

/// Warning shown when a drop skips one or more files that are not `.sup` or `.mkv`.
///
/// The count is for that drop, not the running total of skipped rows. A supported-only
/// drop does not produce a banner. An existing-file Skip is not an unsupported file.
public struct SkippedDropBanner: Equatable, Sendable {
    public var skippedCount: Int
    /// Files from the same drop that were queued to convert.
    public var queuedCount: Int

    public init(skippedCount: Int, queuedCount: Int) {
        self.skippedCount = max(0, skippedCount)
        self.queuedCount = max(0, queuedCount)
    }

    /// Nil when this drop skipped no unsupported files. A supported-only drop does not replace a banner.
    public static func recorded(skippedFileCount: Int, queuedCount: Int) -> SkippedDropBanner? {
        guard skippedFileCount > 0 else { return nil }
        return SkippedDropBanner(skippedCount: skippedFileCount, queuedCount: queuedCount)
    }

    public var isSkippedOnly: Bool { queuedCount == 0 }

    public var title: String {
        if skippedCount == 1 {
            return "1 file skipped: not .sup or .mkv"
        }
        return "\(skippedCount) files skipped: not .sup or .mkv"
    }

    public static let skippedOnlyDetail = "Nothing was queued to convert. PGS2SRT reads .sup and .mkv files."

    /// Second line only when nothing in the drop was queued. A mixed drop would make that sentence false.
    public var detail: String? {
        isSkippedOnly ? Self.skippedOnlyDetail : nil
    }

    public var accessibilityLabel: String {
        if let detail {
            return "Warning. \(title). \(detail)"
        }
        return "Warning. \(title)."
    }
}
