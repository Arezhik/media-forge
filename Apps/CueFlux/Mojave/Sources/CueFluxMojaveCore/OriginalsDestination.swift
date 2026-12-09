import Foundation

/// Where originals go when the user picks another folder.
/// The scanned folder's own name is the folder created under the chosen folder, even when `scannedRoot` is a symlink.
public struct AnotherFolderTarget: Equatable, Sendable {
    public var scannedRoot: URL
    public var chosenFolder: URL
    public var caseSensitive: Bool

    public init(scannedRoot: URL, chosenFolder: URL, caseSensitive: Bool) {
        self.scannedRoot = scannedRoot
        self.chosenFolder = chosenFolder
        self.caseSensitive = caseSensitive
    }

    /// Chosen folder plus the scanned folder's name. A root of `/` or an empty name uses `volumeName`.
    public func destinationRoot(volumeName: String) -> URL {
        let name = scannedRoot.lastPathComponent
        let folderName = (name.isEmpty || name == "/") ? volumeName : name
        return chosenFolder.appendingPathComponent(folderName, isDirectory: true)
    }

    /// Destination for one file, or nil when `file` is not inside `scannedRoot`.
    /// Both sides are standardized and symlink-resolved. The relative path keeps every subfolder.
    public func destination(for file: URL, volumeName: String = "") -> URL? {
        let rootParts = OriginalsPaths.components(of: scannedRoot)
        let fileParts = OriginalsPaths.components(of: file)
        guard fileParts.count >= rootParts.count else { return nil }
        for index in rootParts.indices {
            guard OriginalsPaths.same(fileParts[index], rootParts[index], caseSensitive: caseSensitive) else {
                return nil
            }
        }
        var destination = destinationRoot(volumeName: volumeName)
        for part in fileParts.dropFirst(rootParts.count) {
            destination.appendPathComponent(part)
        }
        return destination
    }

    /// Bytes the chosen volume must hold for originals that move onto it.
    /// Same-volume files add nothing. Unknown volume ids count as a different volume.
    /// The 5% and 1 MiB margin from `OptimizeSpace` is applied once to the sum, and only when that sum is non-zero.
    public static func destinationBytesNeeded(
        files: [(url: URL, size: Int64)],
        chosen: URL,
        volumeID: (URL) -> String?
    ) -> Int64 {
        let chosenID = volumeID(chosen)
        var sum: Int64 = 0
        for file in files {
            let fileID = volumeID(file.url)
            let sameVolume = chosenID != nil && fileID != nil && chosenID == fileID
            if sameVolume { continue }
            let size = max(Int64(0), file.size)
            if sum > Int64.max - size {
                sum = Int64.max
            } else {
                sum += size
            }
        }
        if sum == 0 { return 0 }
        return OptimizeSpace.bytesNeeded(largestFile: sum)
    }
}

public enum AnotherFolderRefusal: Equatable, Sendable {
    case inside
    case isScanned
    case parentOfScanned

    /// Compares standardized, symlink-resolved path components.
    /// Each component is canonical-precomposed and, unless `caseSensitive`, lowercased.
    /// "Extras2" is not inside "Extras". A grandparent or a sibling is allowed.
    public static func refusal(scanned: URL, chosen: URL, caseSensitive: Bool) -> AnotherFolderRefusal? {
        let scannedParts = OriginalsPaths.components(of: scanned)
        let chosenParts = OriginalsPaths.components(of: chosen)
        if OriginalsPaths.equal(scannedParts, chosenParts, caseSensitive: caseSensitive) {
            return .isScanned
        }
        if OriginalsPaths.hasPrefix(chosenParts, scannedParts, caseSensitive: caseSensitive),
           chosenParts.count > scannedParts.count {
            return .inside
        }
        if let name = scannedParts.last {
            let parent = chosenParts + [name]
            if OriginalsPaths.equal(parent, scannedParts, caseSensitive: caseSensitive) {
                return .parentOfScanned
            }
        }
        return nil
    }
}

public enum AnotherFolderStatus: Equatable, Sendable {
    case noFolder
    case unavailable(name: String)
    case inside
    case isScanned
    case parentOfScanned
    case notWritable(name: String)
    case ready(destinationRoot: URL)

    /// First match wins: noFolder, unavailable, inside, isScanned, parentOfScanned, notWritable, ready.
    /// With no scanned folder the three refusal checks are skipped. This never creates a folder.
    public static func status(
        chosen: URL?,
        scanned: URL?,
        caseSensitive: Bool,
        exists: (URL) -> Bool,
        isWritable: (URL) -> Bool,
        displayName: (URL) -> String
    ) -> AnotherFolderStatus {
        guard let chosen else { return .noFolder }
        guard exists(chosen) else { return .unavailable(name: displayName(chosen)) }
        if let scanned,
           let refusal = AnotherFolderRefusal.refusal(scanned: scanned, chosen: chosen, caseSensitive: caseSensitive) {
            switch refusal {
            case .inside:
                return .inside
            case .isScanned:
                return .isScanned
            case .parentOfScanned:
                return .parentOfScanned
            }
        }
        guard isWritable(chosen) else { return .notWritable(name: displayName(chosen)) }
        let root: URL
        if let scanned {
            let target = AnotherFolderTarget(
                scannedRoot: scanned,
                chosenFolder: chosen,
                caseSensitive: caseSensitive
            )
            root = target.destinationRoot(volumeName: displayName(scanned))
        } else {
            root = chosen
        }
        return .ready(destinationRoot: root)
    }
}

public struct ChosenFolderRecord: Codable, Equatable, Sendable {
    public var path: String
    public var bookmark: Data?

    public static let pathKey = "originalsChosenFolderPath"
    public static let bookmarkKey = "originalsChosenFolderBookmark"

    public init(path: String, bookmark: Data?) {
        self.path = path
        self.bookmark = bookmark
    }

    /// Nil when the path key is absent. A missing bookmark is a record with `bookmark == nil`.
    public static func load(from defaults: UserDefaults) -> ChosenFolderRecord? {
        guard let path = defaults.string(forKey: pathKey) else { return nil }
        return ChosenFolderRecord(path: path, bookmark: defaults.data(forKey: bookmarkKey))
    }

    /// Stores the path and the bookmark as separate defaults. A nil bookmark removes that key.
    public func save(to defaults: UserDefaults) {
        defaults.set(path, forKey: Self.pathKey)
        if let bookmark {
            defaults.set(bookmark, forKey: Self.bookmarkKey)
        } else {
            defaults.removeObject(forKey: Self.bookmarkKey)
        }
    }
}

private enum OriginalsPaths {
    static func resolved(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL
    }

    static func components(of url: URL) -> [String] {
        resolved(url).pathComponents.filter { !$0.isEmpty && $0 != "." }
    }

    static func normalized(_ component: String, caseSensitive: Bool) -> String {
        let mapped = component.precomposedStringWithCanonicalMapping
        if caseSensitive { return mapped }
        return mapped.lowercased()
    }

    static func same(_ left: String, _ right: String, caseSensitive: Bool) -> Bool {
        normalized(left, caseSensitive: caseSensitive) == normalized(right, caseSensitive: caseSensitive)
    }

    static func equal(_ left: [String], _ right: [String], caseSensitive: Bool) -> Bool {
        guard left.count == right.count else { return false }
        for index in left.indices {
            if !same(left[index], right[index], caseSensitive: caseSensitive) { return false }
        }
        return true
    }

    static func hasPrefix(_ path: [String], _ prefix: [String], caseSensitive: Bool) -> Bool {
        guard path.count >= prefix.count else { return false }
        for index in prefix.indices {
            if !same(path[index], prefix[index], caseSensitive: caseSensitive) { return false }
        }
        return true
    }
}
