import Foundation

public enum ScanFolderError: Error, Equatable, Sendable {
    case unreadable
}

/// Lists `.mp4` and `.m4v` files under a folder, including every child folder.
/// Hidden names and package bundles are skipped. Existing `.mkv` files are never listed.
public struct FolderScanner: Sendable {
    public init() {}

    public func scan(folder: URL) throws -> [ScannedFile] {
        let root = folder.standardizedFileURL
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ScanFolderError.unreadable
        }
        guard manager.isReadableFile(atPath: root.path) else {
            throw ScanFolderError.unreadable
        }
        var found: [ScannedFile] = []
        var visited: Set<String> = []
        try walk(folder: root, root: root, manager: manager, found: &found, visited: &visited)
        return found.sorted { $0.url.path < $1.url.path }
    }

    private func walk(
        folder: URL,
        root: URL,
        manager: FileManager,
        found: inout [ScannedFile],
        visited: inout Set<String>
    ) throws {
        let key = folder.standardizedFileURL.path
        if visited.contains(key) { return }
        visited.insert(key)
        let names: [String]
        do {
            names = try manager.contentsOfDirectory(atPath: folder.path)
        } catch {
            if folder.standardizedFileURL.path == root.standardizedFileURL.path {
                throw ScanFolderError.unreadable
            }
            return
        }
        for name in names {
            if Self.isHidden(name) { continue }
            let url = folder.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            let exists = manager.fileExists(atPath: url.path, isDirectory: &isDirectory)
            if exists && isDirectory.boolValue {
                if Self.isPackage(name) { continue }
                try walk(folder: url, root: root, manager: manager, found: &found, visited: &visited)
                continue
            }
            guard Self.isMovie(name) else { continue }
            found.append(
                ScannedFile(
                    url: url,
                    name: name,
                    relativeFolder: Self.relativeFolder(file: url, root: root)
                )
            )
        }
    }

    static func relativeFolder(file: URL, root: URL) -> String {
        let rootURL = root.standardizedFileURL
        let directory = file.deletingLastPathComponent().standardizedFileURL
        if directory.path == rootURL.path { return "" }
        let rootPath = rootURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        let directoryPath = directory.path
        guard directoryPath.hasPrefix(prefix) else { return "" }
        return String(directoryPath.dropFirst(prefix.count))
    }

    private static func isHidden(_ name: String) -> Bool {
        name.hasPrefix(".") && name != "." && name != ".."
    }

    static func isMovie(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension
        return ext.compare("mp4", options: [.caseInsensitive]) == .orderedSame
            || ext.compare("m4v", options: [.caseInsensitive]) == .orderedSame
    }

    /// Same package extensions CueFlux Mojave skips when it walks a folder.
    private static func isPackage(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension
        guard !ext.isEmpty else { return false }
        return packageExtensions.contains(ext.lowercased())
    }

    private static let packageExtensions: Set<String> = [
        "app", "appex", "bundle", "framework", "plugin", "kext", "xctest",
        "qlgenerator", "saver", "mdimporter", "prefpane", "service",
        "component", "pkg", "mpkg", "photoslibrary", "tvlibrary",
        "musiclibrary", "imovielibrary", "aplibrary", "playground", "playgroundbook",
        "xcodeproj", "xcworkspace", "xcframework", "dsym", "rtfd",
        "band", "logicx", "fcpbundle", "key", "pages", "numbers",
        "scptd", "workflow", "action", "icon", "wdgt", "sparsebundle", "docset"
    ]
}
