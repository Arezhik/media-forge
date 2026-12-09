import Foundation

/// User-facing sentences for a failed another-folder replace. `OptimizeFailure` factories use these.
enum AnotherFolderCopy {
    static func unavailable(_ displayName: String) -> String {
        "“\(displayName)” isn’t available. The original wasn’t changed and the copy was deleted. Reconnect and try again. Later files fail the same way."
    }

    static func moveFailed(_ displayName: String, reason: String) -> String {
        "The original couldn’t be moved to “\(displayName)”: \(reason). Nothing was replaced and the copy was deleted."
    }
}

enum AnotherFolderMoveError: Error, Equatable {
    case destinationMissing(displayName: String)
    case failed(displayName: String, reason: String)
}

/// Same-volume rename, or a cross-volume copy, size check, and swap, into a chosen folder.
///
/// The chosen folder is never created. Layout directories are created one component at a time.
/// Nothing is created at `/Volumes` or at a volume mount directly under it.
enum AnotherFolderMove {
    /// Compares `FileAttributeKey.systemNumber`. Unknown ids count as a different volume.
    static func sameVolume(_ lhs: URL, _ rhs: URL) -> Bool {
        guard let left = systemNumber(of: lhs), let right = systemNumber(of: rhs) else {
            return false
        }
        return left == right
    }

    static func displayName(of url: URL) -> String {
        let name = url.lastPathComponent
        if name.isEmpty || name == "/" { return url.path }
        return name
    }

    /// Path components of `directory` strictly under `root`, or nil when `directory` is outside `root`.
    static func relativeComponents(from root: URL, to directory: URL) -> [String]? {
        let rootURL = root.standardizedFileURL.resolvingSymlinksInPath()
        let directoryURL = directory.standardizedFileURL.resolvingSymlinksInPath()
        let rootPath = rootURL.path
        let directoryPath = directoryURL.path
        if rootPath == directoryPath { return [] }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard directoryPath.hasPrefix(prefix) else { return nil }
        let parts = directoryPath.dropFirst(prefix.count).split(separator: "/").map(String.init)
        if parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) { return nil }
        return parts
    }

    /// Moves `original` under the chosen folder and puts `temp` at the original path.
    static func perform(
        original: URL,
        temp: URL,
        chosenFolder: URL,
        relativeDirectory: [String],
        fileName: String,
        displayName: String,
        sameVolume: (URL, URL) -> Bool,
        copyItem: (URL, URL) throws -> Void,
        moveItem: (URL, URL) throws -> Void,
        replaceItem: (URL, URL) throws -> Void
    ) throws {
        guard existingDirectory(chosenFolder) else {
            deleteIfPresent(temp)
            throw AnotherFolderMoveError.destinationMissing(displayName: displayName)
        }
        let directory: URL
        do {
            directory = try layoutDirectory(under: chosenFolder, components: relativeDirectory)
        } catch {
            deleteIfPresent(temp)
            throw AnotherFolderMoveError.failed(displayName: displayName, reason: reasonText(error))
        }
        if sameVolume(original, chosenFolder) {
            let final = FileReplacer.originalsDestination(folder: directory, name: fileName, exists: fileExists)
            try sameVolumeReplace(
                original: original,
                temp: temp,
                final: final,
                displayName: displayName,
                moveItem: moveItem
            )
            return
        }
        try crossVolumeReplace(
            original: original,
            temp: temp,
            directory: directory,
            fileName: fileName,
            displayName: displayName,
            copyItem: copyItem,
            moveItem: moveItem,
            replaceItem: replaceItem
        )
    }

    // MARK: - Same volume

    private static func sameVolumeReplace(
        original: URL,
        temp: URL,
        final: URL,
        displayName: String,
        moveItem: (URL, URL) throws -> Void
    ) throws {
        do {
            try moveItem(original, final)
        } catch {
            deleteIfPresent(temp)
            throw AnotherFolderMoveError.failed(displayName: displayName, reason: reasonText(error))
        }
        do {
            try moveItem(temp, original)
        } catch {
            if !FileManager.default.fileExists(atPath: original.path) {
                try? moveItem(final, original)
            }
            deleteIfPresent(temp)
            throw AnotherFolderMoveError.failed(displayName: displayName, reason: reasonText(error))
        }
    }

    // MARK: - Cross volume

    private static func crossVolumeReplace(
        original: URL,
        temp: URL,
        directory: URL,
        fileName: String,
        displayName: String,
        copyItem: (URL, URL) throws -> Void,
        moveItem: (URL, URL) throws -> Void,
        replaceItem: (URL, URL) throws -> Void
    ) throws {
        let partial = directory.appendingPathComponent(".\(fileName).cueflux-partial")
        deleteIfPresent(partial)
        var createdFinal: URL?
        do {
            try copyItem(original, partial)
            guard sizesMatch(original: original, partial: partial) else {
                throw AnotherFolderMoveFailure(description: "The copied file size did not match the original.")
            }
            // Recompute the clash number in case the name appeared while the copy ran.
            let final = FileReplacer.originalsDestination(folder: directory, name: fileName, exists: fileExists)
            let finalExisted = fileExists(final.path)
            try moveItem(partial, final)
            if !finalExisted {
                createdFinal = final
            }
            try replaceItem(original, temp)
        } catch {
            deleteIfPresent(partial)
            if let createdFinal {
                deleteIfPresent(createdFinal)
            }
            deleteIfPresent(temp)
            throw AnotherFolderMoveError.failed(displayName: displayName, reason: reasonText(error))
        }
    }

    // MARK: - Layout

    /// Creates each component under `root` with `withIntermediateDirectories: false`.
    /// An existing directory is kept. `root` itself is never created.
    static func layoutDirectory(under root: URL, components: [String]) throws -> URL {
        var cursor = root.standardizedFileURL.resolvingSymlinksInPath()
        for component in components {
            if component.isEmpty || component == "." { continue }
            if component == ".." || component.contains("/") {
                throw AnotherFolderMoveFailure(description: "The destination path left the chosen folder.")
            }
            cursor = cursor.appendingPathComponent(component, isDirectory: true)
            guard isStrictDescendant(cursor, of: root) else {
                throw AnotherFolderMoveFailure(description: "The destination path left the chosen folder.")
            }
            try createOneComponent(cursor)
        }
        return cursor
    }

    private static func createOneComponent(_ url: URL) throws {
        if refusesVolumeCreation(url) {
            throw AnotherFolderMoveFailure(description: "Refusing to create a folder under /Volumes.")
        }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) {
            if isDirectory.boolValue { return }
            throw AnotherFolderMoveFailure(description: "A file is where a folder needs to go.")
        }
        do {
            try FileManager.default.createDirectory(
                at: url,
                withIntermediateDirectories: false,
                attributes: nil
            )
        } catch {
            var isDirectoryAfter: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectoryAfter),
               isDirectoryAfter.boolValue {
                return
            }
            throw error
        }
    }

    /// True for `/Volumes` and `/Volumes/<name>`, which are volume mounts, not layout folders.
    static func refusesVolumeCreation(_ url: URL) -> Bool {
        let parts = url.standardizedFileURL.path.split(separator: "/").map(String.init)
        return parts.first == "Volumes" && parts.count <= 2
    }

    // MARK: - Files

    private static func existingDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private static func fileExists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    private static func sizesMatch(original: URL, partial: URL) -> Bool {
        guard let expected = byteCount(of: original), let actual = byteCount(of: partial) else {
            return false
        }
        return expected == actual
    }

    private static func byteCount(of url: URL) -> Int64? {
        guard
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
            let size = attributes[.size] as? NSNumber
        else { return nil }
        return size.int64Value
    }

    private static func systemNumber(of url: URL) -> UInt64? {
        guard
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
            let number = attributes[.systemNumber] as? NSNumber
        else { return nil }
        return number.uint64Value
    }

    private static func deleteIfPresent(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private static func isStrictDescendant(_ child: URL, of parent: URL) -> Bool {
        let parentPath = parent.standardizedFileURL.resolvingSymlinksInPath().path
        let childPath = child.standardizedFileURL.resolvingSymlinksInPath().path
        let prefix = parentPath.hasSuffix("/") ? parentPath : parentPath + "/"
        return childPath.hasPrefix(prefix)
    }

    private static func reasonText(_ error: Error) -> String {
        if let failure = error as? ReplaceFailure {
            return failure.reason
        }
        if let failure = error as? AnotherFolderMoveFailure {
            return failure.description
        }
        let text = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "The move failed." : text
    }
}

private struct AnotherFolderMoveFailure: Error, CustomStringConvertible {
    var description: String
}
