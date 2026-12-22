import Foundation

public enum ScanFolderError: Error, Equatable, Sendable {
    case unreadable
}

public enum FolderScanEvent: Equatable, Sendable {
    case counting
    case progress(checked: Int, total: Int)
    case file(ScannedFile)
}

/// Lists `.mkv` files and inspects each one. Hidden folders, packages, and `Originals` are skipped.
public struct FolderScanner: Sendable {
    public var scheduler: any CuesReadScheduling
    public var cache: ScanCache?

    public init(scheduler: any CuesReadScheduling = BoundedCuesReadScheduler(), cache: ScanCache? = nil) {
        self.scheduler = scheduler
        self.cache = cache
    }

    public func scan(folder: URL, scanChildFolders: Bool) -> AsyncThrowingStream<FolderScanEvent, Error> {
        let scheduler = self.scheduler
        let cache = self.cache
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    continuation.yield(.counting)
                    let listed = try await Self.list(folder: folder, scanChildFolders: scanChildFolders)
                    try Task.checkCancellation()
                    scheduler.noteReadGate(for: listed.map(\.url.path))
                    let total = listed.count
                    if total == 0 {
                        continuation.yield(.progress(checked: 0, total: 0))
                        continuation.finish()
                        return
                    }
                    var nextIndex = 0
                    var checked = 0
                    try await withThrowingTaskGroup(of: ScannedFile.self) { group in
                        func addNext() {
                            guard nextIndex < listed.count else { return }
                            let item = listed[nextIndex]
                            nextIndex += 1
                            group.addTask {
                                try Task.checkCancellation()
                                let status: CuesStatus
                                if let cache, let cached = cache.lookup(path: item.url.path, size: item.size, modified: item.modified) {
                                    status = cached
                                } else {
                                    let inspection = await scheduler.inspect(item.url)
                                    cache?.store(
                                        path: item.url.path,
                                        size: item.size,
                                        modified: item.modified,
                                        status: inspection.status
                                    )
                                    status = inspection.status
                                }
                                try Task.checkCancellation()
                                return ScannedFile(
                                    url: item.url,
                                    name: item.name,
                                    relativeFolder: item.relativeFolder,
                                    size: item.size,
                                    status: status
                                )
                            }
                        }
                        let width = 4
                        for _ in 0..<min(width, listed.count) { addNext() }
                        continuation.yield(.progress(checked: 1, total: total))
                        while let file = try await group.next() {
                            try Task.checkCancellation()
                            checked += 1
                            continuation.yield(.file(file))
                            let shown = min(checked + 1, total)
                            continuation.yield(.progress(checked: shown, total: total))
                            addNext()
                        }
                    }
                    try Task.checkCancellation()
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    static func relativeFolder(file: URL, root: URL) -> String {
        let rootURL = root.standardizedFileURL
        let directory = file.deletingLastPathComponent().standardizedFileURL
        if directory.path == rootURL.path {
            return rootURL.lastPathComponent
        }
        let rootPath = rootURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        let directoryPath = directory.path
        if directoryPath.hasPrefix(prefix) {
            let relative = directoryPath.dropFirst(prefix.count)
            if relative.isEmpty { return rootURL.lastPathComponent }
            return String(relative)
        }
        return rootURL.lastPathComponent
    }

    private struct ListedFile: Sendable {
        var url: URL
        var name: String
        var relativeFolder: String
        var size: Int64
        var modified: Date?
    }

    private static func list(folder: URL, scanChildFolders: Bool) async throws -> [ListedFile] {
        let root = folder
        return try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let manager = FileManager.default
            var isDirectory: ObjCBool = false
            guard manager.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw ScanFolderError.unreadable
            }
            guard manager.isReadableFile(atPath: root.path) else {
                throw ScanFolderError.unreadable
            }
            var found: [ListedFile] = []
            if scanChildFolders {
                try walk(folder: root, root: root, manager: manager, found: &found)
            } else {
                // Crash leftovers match a strict UUID name. A scan never runs beside an active optimize.
                CueFluxWorkFiles.removeStale(in: root)
                let names = try manager.contentsOfDirectory(atPath: root.path)
                for name in names {
                    try Task.checkCancellation()
                    if Self.isHidden(name) { continue }
                    let url = root.appendingPathComponent(name)
                    var childIsDirectory: ObjCBool = false
                    if manager.fileExists(atPath: url.path, isDirectory: &childIsDirectory), childIsDirectory.boolValue {
                        continue
                    }
                    guard isMKV(name) else { continue }
                    found.append(listed(url: url, name: name, root: root, manager: manager))
                }
            }
            return found.sorted { $0.url.path < $1.url.path }
        }.value
    }

    private static func walk(folder: URL, root: URL, manager: FileManager, found: inout [ListedFile]) throws {
        try Task.checkCancellation()
        // Before listing, so a leftover alias from a crashed run is not left beside the real files.
        CueFluxWorkFiles.removeStale(in: folder)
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
            try Task.checkCancellation()
            if isHidden(name) { continue }
            let url = folder.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            let exists = manager.fileExists(atPath: url.path, isDirectory: &isDirectory)
            if exists && isDirectory.boolValue {
                if isOriginals(name) || isPackage(name) { continue }
                try walk(folder: url, root: root, manager: manager, found: &found)
                continue
            }
            guard isMKV(name) else { continue }
            found.append(listed(url: url, name: name, root: root, manager: manager))
        }
    }

    private static func listed(url: URL, name: String, root: URL, manager: FileManager) -> ListedFile {
        let attributes = try? manager.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let modified = attributes?[.modificationDate] as? Date
        return ListedFile(
            url: url,
            name: name,
            relativeFolder: relativeFolder(file: url, root: root),
            size: size,
            modified: modified
        )
    }

    private static func isHidden(_ name: String) -> Bool {
        name.hasPrefix(".") && name != "." && name != ".."
    }

    private static func isOriginals(_ name: String) -> Bool {
        name.compare("Originals", options: [.caseInsensitive]) == .orderedSame
    }

    private static func isMKV(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension
        return ext.compare("mkv", options: [.caseInsensitive]) == .orderedSame
    }

    /// Same package extensions MKVForge skips when it walks a folder.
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
