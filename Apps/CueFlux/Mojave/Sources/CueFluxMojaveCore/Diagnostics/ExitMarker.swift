import Foundation

/// The marker's contents: what the app was doing, refreshed every few seconds.
public struct RunSnapshot: Codable, Equatable {
    public var launch: String
    public var appVersion: String
    public var appBuild: String
    public var processID: Int32
    public var launched: Date
    public var written: Date
    public var activity: String

    public init(launch: String, appVersion: String, appBuild: String, processID: Int32, launched: Date, written: Date, activity: String) {
        self.launch = launch
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.processID = processID
        self.launched = launched
        self.written = written
        self.activity = activity
    }
}

public enum PreviousExit: String, Equatable {
    case crashed
    case hung
    case unexplained
}

/// The last run did not quit cleanly. Any leftover file counts, force quit and power loss included.
public struct PreviousRunReport: Equatable {
    public var exit: PreviousExit
    public var attachments: [URL]
    public var snapshot: RunSnapshot?
}

public enum ExitMarker {
    /// A crash file wins over a hang file, which wins over a bare marker. Nothing left means a clean quit.
    public static func classify(marker: Bool, crash: Bool, hang: Bool) -> PreviousExit? {
        switch (crash, hang, marker) {
        case (true, _, _): return .crashed
        case (false, true, _): return .hung
        case (false, false, true): return .unexplained
        default: return nil
        }
    }

    /// True only when the file exists and its size is 0. An unreadable size counts as non-empty.
    static func isEmptyFile(_ url: URL) -> Bool {
        let files = FileManager.default
        guard files.fileExists(atPath: url.path) else { return false }
        guard let attributes = try? files.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else {
            return false
        }
        return size.int64Value == 0
    }

    /// Call once at launch before `write`. Moves leftovers to `lastRun` and reports them.
    public static func takeReport(_ paths: DiagnosticsPaths) -> PreviousRunReport? {
        let files = FileManager.default
        if isEmptyFile(paths.crash) {
            try? files.removeItem(at: paths.crash)
        }
        let found = [paths.marker, paths.crash, paths.hang].map { files.fileExists(atPath: $0.path) }
        guard let exit = classify(marker: found[0], crash: found[1], hang: found[2]) else { return unresolvedReport(paths) }
        let snapshot = found[0] ? read(paths.marker) : nil
        try? files.removeItem(at: paths.lastRun)
        try? files.createDirectory(at: paths.lastRun, withIntermediateDirectories: true, attributes: nil)
        var attachments: [URL] = []
        for (index, source) in [paths.marker, paths.crash, paths.hang].enumerated() where found[index] {
            let destination = paths.lastRun.appendingPathComponent(source.lastPathComponent)
            do {
                try files.moveItem(at: source, to: destination)
                attachments.append(destination)
            } catch {
                continue
            }
        }
        return PreviousRunReport(exit: exit, attachments: attachments, snapshot: snapshot)
    }

    /// A prompt that was cancelled or never answered must come back at the next launch.
    /// Reads `lastRun` only. Does not move or delete anything.
    public static func unresolvedReport(_ paths: DiagnosticsPaths) -> PreviousRunReport? {
        let files = FileManager.default
        guard files.fileExists(atPath: paths.lastRun.path) else { return nil }
        let stored = [paths.marker, paths.crash, paths.hang].map { paths.lastRun.appendingPathComponent($0.lastPathComponent) }
        let found = stored.map { files.fileExists(atPath: $0.path) }
        guard let exit = classify(marker: found[0], crash: found[1], hang: found[2]) else { return nil }
        let attachments = stored.enumerated().compactMap { index, url in found[index] ? url : nil }
        let snapshot = found[0] ? read(stored[0]) : nil
        return PreviousRunReport(exit: exit, attachments: attachments, snapshot: snapshot)
    }

    public static func clearLastRun(_ paths: DiagnosticsPaths) {
        try? FileManager.default.removeItem(at: paths.lastRun)
    }

    @discardableResult
    public static func write(_ snapshot: RunSnapshot, to paths: DiagnosticsPaths) -> Bool {
        do {
            try FileManager.default.createDirectory(at: paths.folder, withIntermediateDirectories: true, attributes: nil)
            try encoded(snapshot).write(to: paths.marker, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// Rewrites the marker only while it exists (after a clean quit it stays gone).
    public static func refresh(_ snapshot: RunSnapshot, at paths: DiagnosticsPaths) {
        guard FileManager.default.fileExists(atPath: paths.marker.path) else { return }
        write(snapshot, to: paths)
    }

    /// A normal quit clears the running marker, the hang marker and an empty crash file.
    public static func clear(_ paths: DiagnosticsPaths) {
        let files = FileManager.default
        try? files.removeItem(at: paths.marker)
        try? files.removeItem(at: paths.hang)
        if isEmptyFile(paths.crash) {
            try? files.removeItem(at: paths.crash)
        }
    }

    public static func read(_ url: URL) -> RunSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(RunSnapshot.self, from: data)
    }

    static func encoded(_ snapshot: RunSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(snapshot)
    }
}
