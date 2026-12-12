import Foundation

/// Path components after standardizing, resolving symlinks, and dropping empty and "." pieces.
/// Comparison uses canonical precomposed form, then lowercase when the volume is case-insensitive.
private enum ChosenFolderPaths {
    static func components(of url: URL) -> [String] {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        return resolved.pathComponents.filter { component in
            !component.isEmpty && component != "."
        }
    }

    static func canonical(_ component: String, caseSensitive: Bool) -> String {
        let mapped = component.precomposedStringWithCanonicalMapping
        return caseSensitive ? mapped : mapped.lowercased()
    }

    static func same(_ lhs: [String], _ rhs: [String], caseSensitive: Bool) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (left, right) in zip(lhs, rhs) {
            if canonical(left, caseSensitive: caseSensitive) != canonical(right, caseSensitive: caseSensitive) {
                return false
            }
        }
        return true
    }

    /// `prefix` matches the leading components of `full` and `full` has at least one component after it.
    static func isStrictPrefix(_ prefix: [String], of full: [String], caseSensitive: Bool) -> Bool {
        guard full.count > prefix.count else { return false }
        for (left, right) in zip(prefix, full) {
            if canonical(left, caseSensitive: caseSensitive) != canonical(right, caseSensitive: caseSensitive) {
                return false
            }
        }
        return true
    }
}

/// Where originals land when the user picks another folder: `chosenFolder/<name>/…`.
/// `<name>` is the scanned folder's last component, or `NAME (2)`, `NAME (3)`, … when
/// that folder already belongs to a different scanned folder.
public struct ChosenFolderTarget: Equatable, Sendable {
    public var scannedRoot: URL
    public var chosenFolder: URL
    public var caseSensitive: Bool

    public init(scannedRoot: URL, chosenFolder: URL, caseSensitive: Bool) {
        self.scannedRoot = scannedRoot
        self.chosenFolder = chosenFolder
        self.caseSensitive = caseSensitive
    }

    /// `chosenFolder` plus the scanned folder's own last path component.
    /// A symlink keeps the link's name. An empty component or "/" uses `volumeName`.
    /// This is the unnumbered base. A different scanned folder with the same name uses a numbered sibling.
    public func baseDestinationRoot(volumeName: String) -> URL {
        let component = scannedRoot.lastPathComponent
        let name = (component.isEmpty || component == "/") ? volumeName : component
        return chosenFolder.appendingPathComponent(name, isDirectory: true)
    }

    /// Resolved destination root for this scanned folder. See `destinationPlan`.
    public func destinationRoot(volumeName: String) -> URL {
        destinationPlan(volumeName: volumeName).destinationRoot
    }

    /// The file's path under `destinationRoot`, or nil when `file` is not inside `scannedRoot`.
    /// Subfolders are preserved. A file directly in the scanned root lands in `destinationRoot`.
    public func destination(for file: URL, volumeName: String = "") -> URL? {
        let root = ChosenFolderPaths.components(of: scannedRoot)
        let fileParts = ChosenFolderPaths.components(of: file)
        guard ChosenFolderPaths.isStrictPrefix(root, of: fileParts, caseSensitive: caseSensitive) else {
            return nil
        }
        var destination = destinationRoot(volumeName: volumeName)
        for component in fileParts.dropFirst(root.count) {
            destination.appendPathComponent(component)
        }
        return destination
    }

    /// Bytes to reserve on `chosen`'s volume for files that are not already there.
    /// An unknown volume id counts as a different volume. Negative sizes count as 0.
    /// The sum saturates at `Int64.max`. A zero sum stays 0; otherwise the free-space margin is applied once.
    public static func destinationBytesNeeded(
        files: [(url: URL, size: Int64)],
        chosen: URL,
        volumeID: (URL) -> String?
    ) -> Int64 {
        let chosenID = volumeID(chosen)
        var sum: Int64 = 0
        for file in files {
            let fileID = volumeID(file.url)
            let sameVolume = chosenID != nil && fileID == chosenID
            if sameVolume {
                continue
            }
            let size = file.size > 0 ? file.size : 0
            let (partial, overflow) = sum.addingReportingOverflow(size)
            if overflow {
                sum = Int64.max
                break
            }
            sum = partial
        }
        if sum == 0 {
            return 0
        }
        return OptimizeSpace.bytesNeeded(largestFile: sum)
    }
}

/// Why a chosen folder cannot hold originals from the scanned folder.
public enum ChosenFolderRefusal: Equatable, Sendable {
    case isScanned
    case inside
    case parentOfScanned

    /// Check order: `isScanned`, then `inside`, then `parentOfScanned`.
    /// "Extras2" is not inside "Extras". A grandparent or a sibling is allowed.
    public static func refusal(scanned: URL, chosen: URL, caseSensitive: Bool) -> ChosenFolderRefusal? {
        let scannedParts = ChosenFolderPaths.components(of: scanned)
        let chosenParts = ChosenFolderPaths.components(of: chosen)
        if ChosenFolderPaths.same(scannedParts, chosenParts, caseSensitive: caseSensitive) {
            return .isScanned
        }
        if ChosenFolderPaths.isStrictPrefix(scannedParts, of: chosenParts, caseSensitive: caseSensitive) {
            return .inside
        }
        if let last = scannedParts.last,
           ChosenFolderPaths.same(chosenParts + [last], scannedParts, caseSensitive: caseSensitive) {
            return .parentOfScanned
        }
        return nil
    }
}

/// Whether the chosen folder can be used, without creating anything on disk.
public enum ChosenFolderStatus: Equatable, Sendable {
    case noFolder
    case unavailable(name: String)
    case inside
    case isScanned
    case parentOfScanned
    case notWritable(name: String)
    case ready(destinationRoot: URL)

    /// First match wins: no folder, missing, refusal (only when a scan root is known),
    /// not writable, then ready. Refusals are skipped when `scanned` is nil.
    public static func status(
        chosen: URL?,
        scanned: URL?,
        caseSensitive: Bool,
        exists: (URL) -> Bool,
        isWritable: (URL) -> Bool,
        displayName: (URL) -> String
    ) -> ChosenFolderStatus {
        guard let chosen else { return .noFolder }
        if !exists(chosen) {
            return .unavailable(name: displayName(chosen))
        }
        if let scanned,
           let refusal = ChosenFolderRefusal.refusal(
               scanned: scanned,
               chosen: chosen,
               caseSensitive: caseSensitive
           ) {
            switch refusal {
            case .inside:
                return .inside
            case .isScanned:
                return .isScanned
            case .parentOfScanned:
                return .parentOfScanned
            }
        }
        if !isWritable(chosen) {
            return .notWritable(name: displayName(chosen))
        }
        let destinationRoot: URL
        if let scanned {
            let target = ChosenFolderTarget(
                scannedRoot: scanned,
                chosenFolder: chosen,
                caseSensitive: caseSensitive
            )
            destinationRoot = target.destinationRoot(volumeName: displayName(scanned))
        } else {
            destinationRoot = chosen
        }
        return .ready(destinationRoot: destinationRoot)
    }
}

/// The user's chosen originals folder, stored as two separate UserDefaults keys.
public struct ChosenFolderRecord: Codable, Equatable, Sendable {
    public static let pathKey = "originalsChosenFolderPath"
    public static let bookmarkKey = "originalsChosenFolderBookmark"

    public var path: String
    public var bookmark: Data?

    public init(path: String, bookmark: Data?) {
        self.path = path
        self.bookmark = bookmark
    }

    /// Nil when the path key is absent. A missing bookmark is a record with `bookmark == nil`.
    public static func load(from defaults: UserDefaults) -> ChosenFolderRecord? {
        guard let path = defaults.string(forKey: pathKey) else { return nil }
        return ChosenFolderRecord(path: path, bookmark: defaults.data(forKey: bookmarkKey))
    }

    /// Writes the path and bookmark keys separately. A nil bookmark removes the bookmark key.
    public func save(to defaults: UserDefaults) {
        defaults.set(path, forKey: Self.pathKey)
        if let bookmark {
            defaults.set(bookmark, forKey: Self.bookmarkKey)
        } else {
            defaults.removeObject(forKey: Self.bookmarkKey)
        }
    }
}
