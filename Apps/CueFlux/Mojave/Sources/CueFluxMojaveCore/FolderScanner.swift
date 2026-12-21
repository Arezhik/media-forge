import Foundation

public enum ScanFolderError: Error, Equatable, Sendable {
    case unreadable
}

public enum FolderScanEvent: Equatable, Sendable {
    case counting
    case progress(checked: Int, total: Int)
    case file(ScannedFile)
}

/// Cancels an in-flight folder scan. `isCancelled` is safe to read from the scan queue.
public final class FolderScanCancel: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

private final class ScanEventSink: @unchecked Sendable {
    private let onEvent: (FolderScanEvent) -> Void

    init(_ onEvent: @escaping (FolderScanEvent) -> Void) {
        self.onEvent = onEvent
    }

    func emit(_ event: FolderScanEvent) {
        onEvent(event)
    }
}

private final class ScanFinishBox: @unchecked Sendable {
    private let onFinish: (Error?) -> Void

    init(_ onFinish: @escaping (Error?) -> Void) {
        self.onFinish = onFinish
    }

    func finish(_ error: Error?) {
        onFinish(error)
    }
}

private final class ScanTally: @unchecked Sendable {
    var checked = 0
}

private final class InspectionBox: @unchecked Sendable {
    let done = DispatchSemaphore(value: 0)
    var value: CuesInspection?
}

/// Lists `.mkv` files and inspects each one. Hidden folders, packages, and `Originals` are skipped.
public struct FolderScanner: Sendable {
    public var scheduler: any CuesReadScheduling
    public var cache: ScanCache?

    public init(scheduler: any CuesReadScheduling = BoundedCuesReadScheduler(), cache: ScanCache? = nil) {
        self.scheduler = scheduler
        self.cache = cache
    }

    @discardableResult
    public func scan(
        folder: URL,
        scanChildFolders: Bool,
        onEvent: @escaping (FolderScanEvent) -> Void,
        onFinish: @escaping (Error?) -> Void
    ) -> FolderScanCancel {
        let scheduler = self.scheduler
        let cache = self.cache
        let cancel = FolderScanCancel()
        let sink = ScanEventSink(onEvent)
        let finish = ScanFinishBox(onFinish)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                if cancel.isCancelled {
                    finish.finish(MojaveCancelled())
                    return
                }
                sink.emit(.counting)
                let listed = try Self.list(folder: folder, scanChildFolders: scanChildFolders, cancel: cancel)
                if cancel.isCancelled {
                    finish.finish(MojaveCancelled())
                    return
                }
                scheduler.noteReadGate(for: listed.map(\.url.path))
                let total = listed.count
                if total == 0 {
                    sink.emit(.progress(checked: 0, total: 0))
                    finish.finish(nil)
                    return
                }
                sink.emit(.progress(checked: 1, total: total))
                let slots = DispatchSemaphore(value: 4)
                let group = DispatchGroup()
                let emitLock = NSLock()
                let tally = ScanTally()
                for item in listed {
                    if cancel.isCancelled { break }
                    slots.wait()
                    if cancel.isCancelled {
                        slots.signal()
                        break
                    }
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        defer {
                            slots.signal()
                            group.leave()
                        }
                        if cancel.isCancelled { return }
                        let file: ScannedFile
                        if let cache, let cached = cache.lookup(path: item.url.path, size: item.size, modified: item.modified) {
                            file = ScannedFile(
                                url: item.url,
                                name: item.name,
                                relativeFolder: item.relativeFolder,
                                size: item.size,
                                status: cached
                            )
                        } else {
                            let box = InspectionBox()
                            scheduler.inspect(item.url) { inspection in
                                box.value = inspection
                                box.done.signal()
                            }
                            box.done.wait()
                            if cancel.isCancelled { return }
                            guard let inspection = box.value else { return }
                            cache?.store(
                                path: item.url.path,
                                size: item.size,
                                modified: item.modified,
                                status: inspection.status
                            )
                            file = ScannedFile(
                                url: item.url,
                                name: item.name,
                                relativeFolder: item.relativeFolder,
                                size: item.size,
                                status: inspection.status
                            )
                        }
                        emitLock.lock()
                        tally.checked += 1
                        let shown = min(tally.checked + 1, total)
                        sink.emit(.file(file))
                        sink.emit(.progress(checked: shown, total: total))
                        emitLock.unlock()
                    }
                }
                group.wait()
                if cancel.isCancelled {
                    finish.finish(MojaveCancelled())
                    return
                }
                finish.finish(nil)
            } catch is MojaveCancelled {
                finish.finish(MojaveCancelled())
            } catch {
                finish.finish(error)
            }
        }
        return cancel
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

    private static func list(folder: URL, scanChildFolders: Bool, cancel: FolderScanCancel) throws -> [ListedFile] {
        if cancel.isCancelled { throw MojaveCancelled() }
        let root = folder
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ScanFolderError.unreadable
        }
        guard manager.isReadableFile(atPath: root.path) else {
            throw ScanFolderError.unreadable
        }
        var found: [ListedFile] = []
        MkcleanAliases.sweep(directory: root)
        if scanChildFolders {
            try walk(folder: root, root: root, manager: manager, found: &found, cancel: cancel)
        } else {
            let names = try manager.contentsOfDirectory(atPath: root.path)
            for name in names {
                if cancel.isCancelled { throw MojaveCancelled() }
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
    }

    private static func walk(
        folder: URL,
        root: URL,
        manager: FileManager,
        found: inout [ListedFile],
        cancel: FolderScanCancel
    ) throws {
        if cancel.isCancelled { throw MojaveCancelled() }
        MkcleanAliases.sweep(directory: folder)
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
            if cancel.isCancelled { throw MojaveCancelled() }
            if isHidden(name) { continue }
            let url = folder.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            let exists = manager.fileExists(atPath: url.path, isDirectory: &isDirectory)
            if exists && isDirectory.boolValue {
                if isOriginals(name) || isPackage(name) { continue }
                try walk(folder: url, root: root, manager: manager, found: &found, cancel: cancel)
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
