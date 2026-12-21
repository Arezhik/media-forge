import Foundation

public enum FileFreshness: Equatable {
    case fresh
    case stale(reason: String)
    case missing
}

public struct FileSnapshot: Equatable {
    public let exists: Bool
    public let fileSizeBytes: Int64?
    public let modifiedAt: Date?

    public init(exists: Bool, fileSizeBytes: Int64?, modifiedAt: Date?) {
        self.exists = exists
        self.fileSizeBytes = fileSizeBytes
        self.modifiedAt = modifiedAt
    }
}

public enum StalenessChecker {
    /// A file is fresh when it exists and its size and modification time match the manifest.
    /// Modification times within one second match, because the manifest stores UTC timestamps at second resolution.
    public static func check(entry: ScanManifestEntry, current: FileSnapshot) -> FileFreshness {
        if !current.exists {
            return .missing
        }
        var reasons: [String] = []
        if let size = current.fileSizeBytes {
            if size != entry.fileSizeBytes {
                reasons.append("file size changed from \(entry.fileSizeBytes) to \(size)")
            }
        } else {
            reasons.append("file size is unavailable")
        }
        if let modified = current.modifiedAt {
            if abs(modified.timeIntervalSince(entry.modifiedAt)) >= 1 {
                reasons.append("modification date changed")
            }
        } else {
            reasons.append("modification date is unavailable")
        }
        if reasons.isEmpty {
            return .fresh
        }
        return .stale(reason: reasons.joined(separator: "; "))
    }

    public static func check(entry: ScanManifestEntry, fileManager: FileManager) -> FileFreshness {
        guard fileManager.fileExists(atPath: entry.path) else {
            return .missing
        }
        guard let attributes = try? fileManager.attributesOfItem(atPath: entry.path) else {
            return .stale(reason: "file metadata could not be read")
        }
        let snapshot = FileSnapshot(
            exists: true,
            fileSizeBytes: int64Value(attributes[.size]),
            modifiedAt: attributes[.modificationDate] as? Date
        )
        return check(entry: entry, current: snapshot)
    }

    private static func int64Value(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber {
            return number.int64Value
        }
        if let number = value as? Int64 {
            return number
        }
        if let number = value as? Int {
            return Int64(number)
        }
        if let number = value as? UInt64 {
            return Int64(number)
        }
        return nil
    }
}
