import Foundation

public enum FolderSide: Hashable, Sendable {
    case source
    case target
}

public enum PlanError: Error, Equatable, Sendable {
    /// Every side that is missing or not a directory, with the path that was checked.
    case notAFolder([FolderSide: String])
    /// One or both folders have no pairable files. Source is listed before target.
    case empty([FolderSide])
    case countMismatch(source: Int, target: Int)
}

public enum ClashReason: Equatable, Sendable {
    case duplicateNewName
    case overwritesExistingFile
}

public struct RenameRow: Equatable, Sendable {
    public let index: Int
    public let currentName: String
    public let newName: String
    public var changes: Bool { currentName != newName }
    public var clash: ClashReason?

    public init(index: Int, currentName: String, newName: String, clash: ClashReason? = nil) {
        self.index = index
        self.currentName = currentName
        self.newName = newName
        self.clash = clash
    }
}

public struct RenamePlan: Equatable, Sendable {
    public let targetFolder: URL
    public let rows: [RenameRow]
    public var clashCount: Int { rows.filter { $0.clash != nil }.count }
    public var changingCount: Int { rows.filter(\.changes).count }

    public init(targetFolder: URL, rows: [RenameRow]) {
        self.targetFolder = targetFolder
        self.rows = rows
    }
}

public enum RenamePlanner {
    /// Pair sorted source names with sorted target names. Source files are never renamed.
    public static func plan(sourceFolder: URL, targetFolder: URL) -> Result<RenamePlan, PlanError> {
        var bad: [FolderSide: String] = [:]
        if !isDirectory(sourceFolder) { bad[.source] = sourceFolder.path }
        if !isDirectory(targetFolder) { bad[.target] = targetFolder.path }
        if !bad.isEmpty {
            return .failure(.notAFolder(bad))
        }

        let sourceNames: [String]
        let targetNames: [String]
        do {
            sourceNames = try FolderLister.fileNames(in: sourceFolder)
        } catch {
            return .failure(.notAFolder([.source: sourceFolder.path]))
        }
        do {
            targetNames = try FolderLister.fileNames(in: targetFolder)
        } catch {
            return .failure(.notAFolder([.target: targetFolder.path]))
        }

        var emptySides: [FolderSide] = []
        if sourceNames.isEmpty { emptySides.append(.source) }
        if targetNames.isEmpty { emptySides.append(.target) }
        if !emptySides.isEmpty {
            return .failure(.empty(emptySides))
        }
        if sourceNames.count != targetNames.count {
            return .failure(.countMismatch(source: sourceNames.count, target: targetNames.count))
        }

        let existing: [String]
        do {
            existing = try entryNames(in: targetFolder)
        } catch {
            return .failure(.notAFolder([.target: targetFolder.path]))
        }

        let sources = ScriptSort.sorted(sourceNames)
        let targets = ScriptSort.sorted(targetNames)
        var rows: [RenameRow] = []
        rows.reserveCapacity(sources.count)
        for index in sources.indices {
            let proposed = RenameRule.newName(source: sources[index], target: targets[index])
            rows.append(RenameRow(index: index, currentName: targets[index], newName: proposed))
        }
        let planned = assignClashes(rows: rows, existingEntryNames: existing)
        return .success(RenamePlan(targetFolder: targetFolder, rows: planned))
    }

    /// Case-insensitive key used for clash checks (canonical decomposition, then lowercase).
    static func clashKey(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }

    /// Every directory entry, including hidden names, subfolders, and symlinks.
    static func entryNames(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: []
        ).map(\.lastPathComponent)
    }

    /// Marks changing rows. Chains, swaps, and case-only renames are not clashes.
    static func assignClashes(rows: [RenameRow], existingEntryNames: [String]) -> [RenameRow] {
        var newNameCounts: [String: Int] = [:]
        var unchangedKeys = Set<String>()
        var changingCurrentKeys = Set<String>()
        for row in rows {
            if row.changes {
                newNameCounts[clashKey(row.newName), default: 0] += 1
                changingCurrentKeys.insert(clashKey(row.currentName))
            } else {
                unchangedKeys.insert(clashKey(row.currentName))
            }
        }
        let existingKeys = Set(existingEntryNames.map(clashKey))

        return rows.map { row in
            guard row.changes else {
                var unchanged = row
                unchanged.clash = nil
                return unchanged
            }
            let newKey = clashKey(row.newName)
            var updated = row
            if (newNameCounts[newKey] ?? 0) >= 2 || unchangedKeys.contains(newKey) {
                // Shared new name, or the new name is a file that is staying put.
                updated.clash = .duplicateNewName
            } else if existingKeys.contains(newKey) && !changingCurrentKeys.contains(newKey) {
                // Hidden file, subfolder, symlink, or other entry that is not moving away.
                updated.clash = .overwritesExistingFile
            } else {
                updated.clash = nil
            }
            return updated
        }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDirectory = ObjCBool(false)
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }
}
