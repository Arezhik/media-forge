import Foundation

/// Moves an original into the chosen folder and puts the optimized temp in its place.
///
/// File copies, moves, and replaces are injected so tests can simulate another volume.
enum ChosenFolderMove {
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
        replaceItem: (URL, URL) throws -> Void,
        owner: String? = nil
    ) throws {
        var isDirectory: ObjCBool = false
        let folderExists = FileManager.default.fileExists(atPath: chosenFolder.path, isDirectory: &isDirectory)
        guard folderExists, isDirectory.boolValue else {
            deleteQuietly(temp)
            throw ChosenFolderMoveError.destinationMissing(displayName: displayName)
        }

        let directory: URL
        do {
            directory = try layoutDirectory(under: chosenFolder, components: relativeDirectory)
        } catch {
            deleteQuietly(temp)
            throw ChosenFolderMoveError.failed(displayName: displayName, reason: failureReason(error))
        }

        if let owner, let rootName = relativeDirectory.first, !rootName.isEmpty {
            // The marker lives on the destination root. A write failure must not fail the move.
            ChosenFolderOwnerMarker.write(
                owner: owner,
                in: chosenFolder.appendingPathComponent(rootName, isDirectory: true)
            )
        }

        let exists: (String) -> Bool = { path in
            FileManager.default.fileExists(atPath: path)
        }

        if sameVolume(original, chosenFolder) {
            let final = FileReplacer.originalsDestination(folder: directory, name: fileName, exists: exists)
            do {
                try moveItem(original, final)
            } catch {
                deleteQuietly(temp)
                throw ChosenFolderMoveError.failed(displayName: displayName, reason: failureReason(error))
            }
            do {
                try moveItem(temp, original)
            } catch {
                if !FileManager.default.fileExists(atPath: original.path) {
                    try? moveItem(final, original)
                }
                deleteQuietly(temp)
                throw ChosenFolderMoveError.failed(displayName: displayName, reason: failureReason(error))
            }
            return
        }

        let partial = directory.appendingPathComponent(".\(fileName).cueflux-partial")
        if FileManager.default.fileExists(atPath: partial.path) {
            do {
                try FileManager.default.removeItem(at: partial)
            } catch {
                deleteQuietly(temp)
                throw ChosenFolderMoveError.failed(displayName: displayName, reason: failureReason(error))
            }
        }

        var finalURL: URL?
        var deleteFinalOnError = false
        do {
            try copyItem(original, partial)
            guard let originalSize = byteSize(original),
                  let partialSize = byteSize(partial),
                  originalSize == partialSize else {
                throw ChosenFolderLocalFailure(message: "The copied file size did not match the original.")
            }
            let final = FileReplacer.originalsDestination(folder: directory, name: fileName, exists: exists)
            finalURL = final
            if !FileManager.default.fileExists(atPath: final.path) {
                deleteFinalOnError = true
            }
            try moveItem(partial, final)
            try replaceItem(original, temp)
        } catch {
            deleteQuietly(partial)
            if deleteFinalOnError, let finalURL {
                deleteQuietly(finalURL)
            }
            deleteQuietly(temp)
            throw ChosenFolderMoveError.failed(displayName: displayName, reason: failureReason(error))
        }
    }

    /// True when both paths report the same `FileAttributeKey.systemNumber`. Unknown is false.
    static func sameVolume(_ left: URL, _ right: URL) -> Bool {
        guard let leftNumber = systemNumber(left), let rightNumber = systemNumber(right) else {
            return false
        }
        return leftNumber == rightNumber
    }

    /// Last path component, or the full path when that component is empty or `/`.
    static func displayName(of url: URL) -> String {
        let last = url.lastPathComponent
        if last.isEmpty || last == "/" {
            let path = url.path
            return path.isEmpty ? "/" : path
        }
        return last
    }

    /// Components of `directory` strictly under `root` after resolving symlinks.
    /// `[]` when the resolved paths are equal. Nil when outside, or when a component is empty, `.`, or `..`.
    static func relativeComponents(from root: URL, to directory: URL) -> [String]? {
        let rootParts = resolvedComponents(root)
        let directoryParts = resolvedComponents(directory)
        guard directoryParts.count >= rootParts.count else { return nil }
        guard Array(directoryParts.prefix(rootParts.count)) == rootParts else { return nil }
        let rest = Array(directoryParts.dropFirst(rootParts.count))
        if rest.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) {
            return nil
        }
        return rest
    }

    /// Creates each component under `chosenFolder` with no intermediate-directories flag.
    /// Does not create `chosenFolder` itself.
    static func layoutDirectory(under chosenFolder: URL, components: [String]) throws -> URL {
        let root = chosenFolder.standardizedFileURL
        var current = root
        for component in components {
            if component.isEmpty || component == ".." || component.contains("/") {
                throw ChosenFolderLocalFailure(message: "The destination path left the chosen folder.")
            }
            let next = current.appendingPathComponent(component).standardizedFileURL
            if refusesVolumeCreation(next) {
                throw ChosenFolderLocalFailure(message: "Refusing to create a folder under /Volumes.")
            }
            guard isLexicalDescendant(root, next), next.standardizedFileURL.path != root.standardizedFileURL.path else {
                throw ChosenFolderLocalFailure(message: "The destination path left the chosen folder.")
            }

            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: next.path, isDirectory: &isDirectory) {
                if !isDirectory.boolValue {
                    throw ChosenFolderLocalFailure(message: "A file is where a folder needs to go.")
                }
                let resolved = next.resolvingSymlinksInPath().standardizedFileURL
                if relativeComponents(from: root, to: resolved) == nil {
                    throw ChosenFolderLocalFailure(message: "The destination path left the chosen folder.")
                }
            } else {
                try FileManager.default.createDirectory(at: next, withIntermediateDirectories: false)
            }
            current = next
        }
        return current
    }

    /// True for `/Volumes` and `/Volumes/<name>` (first component `Volumes`, at most two components).
    static func refusesVolumeCreation(_ url: URL) -> Bool {
        let parts = url.standardizedFileURL.pathComponents.filter { $0 != "/" }
        guard parts.first == "Volumes" else { return false }
        return parts.count <= 2
    }

    private static func isLexicalDescendant(_ root: URL, _ candidate: URL) -> Bool {
        let rootParts = lexicalComponents(root)
        let parts = lexicalComponents(candidate)
        guard parts.count >= rootParts.count else { return false }
        return Array(parts.prefix(rootParts.count)) == rootParts
    }

    private static func lexicalComponents(_ url: URL) -> [String] {
        url.standardizedFileURL.pathComponents.filter { $0 != "/" }
    }

    private static func resolvedComponents(_ url: URL) -> [String] {
        url.resolvingSymlinksInPath().standardizedFileURL.pathComponents.filter { $0 != "/" }
    }

    private static func failureReason(_ error: Error) -> String {
        if let replace = error as? ReplaceFailure {
            let trimmed = replace.reason.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "The move failed." : replace.reason
        }
        if let local = error as? ChosenFolderLocalFailure {
            let trimmed = local.message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "The move failed." : local.message
        }
        let text = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "The move failed." : text
    }

    private static func byteSize(_ url: URL) -> Int64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] else {
            return nil
        }
        if let number = size as? NSNumber {
            return number.int64Value
        }
        if let number = size as? Int64 {
            return number
        }
        if let number = size as? Int {
            return Int64(number)
        }
        if let number = size as? UInt64, number <= UInt64(Int64.max) {
            return Int64(number)
        }
        return nil
    }

    private static func systemNumber(_ url: URL) -> NSNumber? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let number = attributes[.systemNumber] else {
            return nil
        }
        if let value = number as? NSNumber {
            return value
        }
        if let value = number as? Int {
            return NSNumber(value: value)
        }
        if let value = number as? Int64 {
            return NSNumber(value: value)
        }
        if let value = number as? UInt64 {
            return NSNumber(value: value)
        }
        return nil
    }

    private static func deleteQuietly(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}

enum ChosenFolderMoveError: Error, Equatable, Sendable {
    case destinationMissing(displayName: String)
    case failed(displayName: String, reason: String)
}

struct ChosenFolderLocalFailure: Error, Equatable, Sendable {
    let message: String
}
