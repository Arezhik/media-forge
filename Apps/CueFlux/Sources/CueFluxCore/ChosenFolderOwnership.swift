import Foundation

/// Hidden marker that records which scanned folder owns a chosen-folder destination.
public enum ChosenFolderOwnerMarker {
    public static let fileName = ".cueflux-originals-owner"

    /// UTF-8 owner path, or nil when the marker is missing or unreadable.
    /// Reading does not create the directory or the file.
    static func read(in directory: URL) -> String? {
        let marker = directory.appendingPathComponent(fileName, isDirectory: false)
        guard FileManager.default.fileExists(atPath: marker.path) else { return nil }
        guard let data = try? Data(contentsOf: marker),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        let owner = text.trimmingCharacters(in: .newlines)
        return owner.isEmpty ? nil : owner
    }

    /// Best-effort write. Does nothing when the marker already exists.
    /// A missing directory or a write failure is ignored.
    static func write(owner: String, in directory: URL) {
        let marker = directory.appendingPathComponent(fileName, isDirectory: false)
        if FileManager.default.fileExists(atPath: marker.path) { return }
        do {
            try Data(owner.utf8).write(to: marker, options: .withoutOverwriting)
        } catch {
            return
        }
    }
}

/// Where one scanned folder's originals go under the chosen folder.
/// `baseTakenByAnotherFolder` is the only signal that another scanned folder already owns the base name.
public struct ChosenFolderDestinationPlan: Equatable, Sendable {
    public let baseName: String
    public let resolvedName: String
    public let destinationRoot: URL
    public let baseTakenByAnotherFolder: Bool

    public var usesNumberedSibling: Bool { resolvedName != baseName }

    public init(
        baseName: String,
        resolvedName: String,
        destinationRoot: URL,
        baseTakenByAnotherFolder: Bool = false
    ) {
        self.baseName = baseName
        self.resolvedName = resolvedName
        self.destinationRoot = destinationRoot
        self.baseTakenByAnotherFolder = baseTakenByAnotherFolder
    }
}

extension ChosenFolderTarget {
    /// Standardized, symlink-resolved scanned-root path stored in ownership markers.
    public var ownerPath: String {
        scannedRoot.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// Resolves this scanned folder's destination root without creating anything.
    ///
    /// Candidates are `NAME`, `NAME (2)`, `NAME (3)`, and so on, up to the existing limit.
    /// Pass 1 reuses the first directory whose marker names this scanned folder.
    /// Pass 2 otherwise takes the first missing path or unmarked directory.
    /// A file, or a directory marked for a different scanned folder, is skipped.
    /// `baseTakenByAnotherFolder` is true only when the base name is a directory
    /// marked for a different scanned folder.
    public func destinationPlan(volumeName: String = "") -> ChosenFolderDestinationPlan {
        let baseRoot = baseDestinationRoot(volumeName: volumeName)
        let component = scannedRoot.lastPathComponent
        let baseName = (component.isEmpty || component == "/") ? volumeName : component
        let owner = ownerPath
        let baseTakenByAnotherFolder = baseNameTakenByAnotherFolder(
            baseRoot,
            owner: owner,
            caseSensitive: caseSensitive
        )

        if let reused = firstOwnedDirectory(
            baseName: baseName,
            baseRoot: baseRoot,
            owner: owner,
            caseSensitive: caseSensitive
        ) {
            return ChosenFolderDestinationPlan(
                baseName: baseName,
                resolvedName: reused.name,
                destinationRoot: reused.url,
                baseTakenByAnotherFolder: baseTakenByAnotherFolder
            )
        }

        var index = 1
        while index <= 10_000 {
            let resolvedName = index == 1 ? baseName : "\(baseName) (\(index))"
            let candidate = index == 1
                ? baseRoot
                : chosenFolder.appendingPathComponent(resolvedName, isDirectory: true)
            if canCreateOrAdopt(candidate) {
                return ChosenFolderDestinationPlan(
                    baseName: baseName,
                    resolvedName: resolvedName,
                    destinationRoot: candidate,
                    baseTakenByAnotherFolder: baseTakenByAnotherFolder
                )
            }
            index += 1
        }

        let resolvedName = "\(baseName) (\(index))"
        return ChosenFolderDestinationPlan(
            baseName: baseName,
            resolvedName: resolvedName,
            destinationRoot: chosenFolder.appendingPathComponent(resolvedName, isDirectory: true),
            baseTakenByAnotherFolder: baseTakenByAnotherFolder
        )
    }

    private func baseNameTakenByAnotherFolder(
        _ baseRoot: URL,
        owner: String,
        caseSensitive: Bool
    ) -> Bool {
        guard case .directory = ChosenFolderOwnerPaths.occupancy(at: baseRoot) else { return false }
        guard let marker = ChosenFolderOwnerMarker.read(in: baseRoot) else { return false }
        return !ChosenFolderOwnerPaths.sameOwner(marker, owner, caseSensitive: caseSensitive)
    }

    private func firstOwnedDirectory(
        baseName: String,
        baseRoot: URL,
        owner: String,
        caseSensitive: Bool
    ) -> (name: String, url: URL)? {
        var index = 1
        while index <= 10_000 {
            let resolvedName = index == 1 ? baseName : "\(baseName) (\(index))"
            let candidate = index == 1
                ? baseRoot
                : chosenFolder.appendingPathComponent(resolvedName, isDirectory: true)
            if case .directory = ChosenFolderOwnerPaths.occupancy(at: candidate),
               let marker = ChosenFolderOwnerMarker.read(in: candidate),
               ChosenFolderOwnerPaths.sameOwner(marker, owner, caseSensitive: caseSensitive) {
                return (resolvedName, candidate)
            }
            index += 1
        }
        return nil
    }

    private func canCreateOrAdopt(_ candidate: URL) -> Bool {
        switch ChosenFolderOwnerPaths.occupancy(at: candidate) {
        case .missing:
            return true
        case .directory:
            return ChosenFolderOwnerMarker.read(in: candidate) == nil
        case .file:
            return false
        }
    }
}

/// Same component rules as chosen-folder refusal: standardize, resolve symlinks,
/// drop empty and "." pieces, then compare precomposed form (lowercased when case-insensitive).
fileprivate enum ChosenFolderOwnerPaths {
    static func canUse(_ url: URL, owner: String, caseSensitive: Bool) -> Bool {
        switch occupancy(at: url) {
        case .missing:
            return true
        case .file:
            return false
        case .directory:
            guard let marker = ChosenFolderOwnerMarker.read(in: url) else { return true }
            return sameOwner(marker, owner, caseSensitive: caseSensitive)
        }
    }

    fileprivate enum Occupancy {
        case missing
        case directory
        case file
    }

    fileprivate static func occupancy(at url: URL) -> Occupancy {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return .missing
        }
        return isDirectory.boolValue ? .directory : .file
    }

    fileprivate static func sameOwner(_ stored: String, _ owner: String, caseSensitive: Bool) -> Bool {
        let left = components(of: stored)
        let right = components(of: owner)
        guard left.count == right.count else { return false }
        for (lhs, rhs) in zip(left, right) {
            if canonical(lhs, caseSensitive: caseSensitive) != canonical(rhs, caseSensitive: caseSensitive) {
                return false
            }
        }
        return true
    }

    private static func canonical(_ component: String, caseSensitive: Bool) -> String {
        let mapped = component.precomposedStringWithCanonicalMapping
        return caseSensitive ? mapped : mapped.lowercased()
    }

    private static func components(of path: String) -> [String] {
        let resolved = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        return resolved.pathComponents.filter { component in
            !component.isEmpty && component != "."
        }
    }
}
