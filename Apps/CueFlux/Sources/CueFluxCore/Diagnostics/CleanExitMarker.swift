import Foundation

public enum DiagnosticsFileName {
    public static let running = "running.json"
    public static let crashBreadcrumb = "crash-breadcrumb.txt"
    public static let hangMarker = "hang-marker.txt"
    /// Leftover files from an abnormal exit are moved here at the next launch, for export or email.
    public static let previousRunFolder = "previous-run"
}

/// What the app was doing. Written to `running.json` at launch and every few seconds.
public struct RunStateSnapshot: Codable, Equatable, Sendable {
    public var launchID: String
    public var version: String
    public var build: String
    public var pid: Int32
    public var startedAt: Date
    public var updatedAt: Date
    public var state: String

    public init(launchID: String, version: String, build: String, pid: Int32, startedAt: Date, updatedAt: Date, state: String) {
        self.launchID = launchID
        self.version = version
        self.build = build
        self.pid = pid
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.state = state
    }
}

public enum AbnormalExitKind: String, Equatable, Sendable {
    case crash
    case hang
    case unknown
}

/// The previous run did not quit cleanly. Any leftover marker counts (crash, hang, force quit, power loss).
public struct LaunchDiagnosis: Equatable, Sendable {
    public var kind: AbnormalExitKind
    /// Files now in the previous-run folder.
    public var files: [URL]
    public var lastSnapshot: RunStateSnapshot?

    public init(kind: AbnormalExitKind, files: [URL], lastSnapshot: RunStateSnapshot?) {
        self.kind = kind
        self.files = files
        self.lastSnapshot = lastSnapshot
    }

    /// Crash beats hang beats unknown. Nil when nothing was left behind (clean quit).
    public static func kind(hasRunning: Bool, hasBreadcrumb: Bool, hasHangMarker: Bool) -> AbnormalExitKind? {
        if hasBreadcrumb { return .crash }
        if hasHangMarker { return .hang }
        if hasRunning { return .unknown }
        return nil
    }
}

/// Clean-exit marker: `begin` at launch, `update` while running, `end` in applicationWillTerminate.
public final class CleanExitMarker: @unchecked Sendable {
    public let directory: URL
    private let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
    }

    public var runningURL: URL { directory.appendingPathComponent(DiagnosticsFileName.running) }
    public var crashBreadcrumbURL: URL { directory.appendingPathComponent(DiagnosticsFileName.crashBreadcrumb) }
    public var hangMarkerURL: URL { directory.appendingPathComponent(DiagnosticsFileName.hangMarker) }
    public var previousRunFolder: URL { directory.appendingPathComponent(DiagnosticsFileName.previousRunFolder, isDirectory: true) }

    /// True only when the file exists and its size is 0. An unreadable size counts as not empty.
    private static func isEmptyFile(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else {
            return false
        }
        return size.intValue == 0
    }

    /// Call once at launch, before `begin`. Moves leftovers into the previous-run folder
    /// (replacing what was there) and says what happened. Nil after a clean quit.
    public func collectPreviousRun() -> LaunchDiagnosis? {
        lock.lock()
        defer { lock.unlock() }
        let manager = FileManager.default
        if Self.isEmptyFile(crashBreadcrumbURL) {
            try? manager.removeItem(at: crashBreadcrumbURL)
        }
        let running = manager.fileExists(atPath: runningURL.path)
        let breadcrumb = manager.fileExists(atPath: crashBreadcrumbURL.path)
        let hang = manager.fileExists(atPath: hangMarkerURL.path)
        guard let kind = LaunchDiagnosis.kind(hasRunning: running, hasBreadcrumb: breadcrumb, hasHangMarker: hang) else {
            return unresolvedPreviousRun()
        }
        let snapshot = running ? Self.readSnapshot(runningURL) : nil
        try? manager.removeItem(at: previousRunFolder)
        try? manager.createDirectory(at: previousRunFolder, withIntermediateDirectories: true)
        var moved: [URL] = []
        for (exists, source) in [(running, runningURL), (breadcrumb, crashBreadcrumbURL), (hang, hangMarkerURL)] where exists {
            let target = previousRunFolder.appendingPathComponent(source.lastPathComponent)
            if (try? manager.moveItem(at: source, to: target)) != nil {
                moved.append(target)
            }
        }
        return LaunchDiagnosis(kind: kind, files: moved, lastSnapshot: snapshot)
    }

    /// An earlier launch moved its leftovers into the previous-run folder and the prompt was never resolved.
    private func unresolvedPreviousRun() -> LaunchDiagnosis? {
        let manager = FileManager.default
        let running = previousRunFolder.appendingPathComponent(DiagnosticsFileName.running)
        let breadcrumb = previousRunFolder.appendingPathComponent(DiagnosticsFileName.crashBreadcrumb)
        let hang = previousRunFolder.appendingPathComponent(DiagnosticsFileName.hangMarker)
        let present = [running, breadcrumb, hang].filter { manager.fileExists(atPath: $0.path) }
        guard let kind = LaunchDiagnosis.kind(
            hasRunning: present.contains(running),
            hasBreadcrumb: present.contains(breadcrumb),
            hasHangMarker: present.contains(hang)
        ) else {
            return nil
        }
        let snapshot = present.contains(running) ? Self.readSnapshot(running) : nil
        return LaunchDiagnosis(kind: kind, files: present, lastSnapshot: snapshot)
    }

    /// The prompt was resolved: drop the previous run's leftovers so it does not come back.
    public func clearPreviousRun() {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.removeItem(at: previousRunFolder)
    }

    public func begin(_ snapshot: RunStateSnapshot) throws {
        lock.lock()
        defer { lock.unlock() }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.encode(snapshot).write(to: runningURL, options: .atomic)
    }

    /// Best effort; a failed write keeps the previous snapshot.
    public func update(_ snapshot: RunStateSnapshot) {
        lock.lock()
        defer { lock.unlock() }
        guard FileManager.default.fileExists(atPath: runningURL.path), let data = try? Self.encode(snapshot) else { return }
        try? data.write(to: runningURL, options: .atomic)
    }

    /// A clean quit removes the running marker, the hang marker and an empty crash breadcrumb.
    public func end() {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.removeItem(at: runningURL)
        try? FileManager.default.removeItem(at: hangMarkerURL)
        if Self.isEmptyFile(crashBreadcrumbURL) {
            try? FileManager.default.removeItem(at: crashBreadcrumbURL)
        }
    }

    public static func encode(_ snapshot: RunStateSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try encoder.encode(snapshot)
    }

    public static func readSnapshot(_ url: URL) -> RunStateSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(RunStateSnapshot.self, from: data)
    }
}
