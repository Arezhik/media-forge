import Foundation

/// On-disk and in-memory cache of cues statuses keyed by path, size, and modification time.
///
/// A nil `fileURL` keeps the cache in memory only. The file is loaded on the first lookup, store, or save, never in `init`.
public final class ScanCache: @unchecked Sendable {
    private struct Entry {
        var size: Int64
        var modified: TimeInterval
        var status: CuesStatus
        var recency: Int
    }

    private struct Disk: Codable {
        var version: Int
        var tick: Int
        var entries: [Row]
    }

    private struct Row: Codable {
        var p: String
        var s: Int64
        var m: Double
        var k: String
        var r: String?
        var u: Int
    }

    private let lock = NSLock()
    private let fileURL: URL?
    private let maxEntries: Int
    private let maxBytes: Int

    private var loaded = false
    private var tick = 0
    private var entries: [String: Entry] = [:]
    private var hitCount = 0
    private var missCount = 0

    public init(fileURL: URL?, maxEntries: Int = 50_000, maxBytes: Int = 10_000_000) {
        self.fileURL = fileURL
        self.maxEntries = maxEntries
        self.maxBytes = maxBytes
    }

    /// `<caches>/CueFlux/scan-cache-v1.json`, or nil when the user caches directory is unavailable.
    public static func defaultFileURL() -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        return caches
            .appendingPathComponent("CueFlux", isDirectory: true)
            .appendingPathComponent("scan-cache-v1.json", isDirectory: false)
    }

    /// Returns the cached status when path, size, and modification time all match.
    /// A nil modification time, an unknown path, or a size or time mismatch is a miss.
    public func lookup(path: String, size: Int64, modified: Date?) -> CuesStatus? {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        guard let modified else {
            missCount += 1
            return nil
        }
        let modifiedSeconds = modified.timeIntervalSince1970
        guard var entry = entries[path], entry.size == size, entry.modified == modifiedSeconds else {
            missCount += 1
            return nil
        }
        tick += 1
        entry.recency = tick
        entries[path] = entry
        hitCount += 1
        return entry.status
    }

    /// Inserts or replaces an entry. Nil modification times and `.unreadable` statuses are ignored.
    public func store(path: String, size: Int64, modified: Date?, status: CuesStatus) {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        guard let modified else { return }
        if case .unreadable = status { return }
        tick += 1
        entries[path] = Entry(
            size: size,
            modified: modified.timeIntervalSince1970,
            status: status,
            recency: tick
        )
    }

    /// Trims to the entry and byte limits, then writes the cache atomically.
    /// A nil file URL does nothing. Any file-system or encoding error is swallowed.
    public func save() {
        lock.lock()
        defer { lock.unlock() }
        guard let fileURL else { return }
        loadIfNeeded()
        do {
            let data = try trimmedData()
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // A cache failure must never fail a scan.
        }
    }

    public var hits: Int {
        lock.lock()
        defer { lock.unlock() }
        return hitCount
    }

    public var misses: Int {
        lock.lock()
        defer { lock.unlock() }
        return missCount
    }

    public func resetCounters() {
        lock.lock()
        defer { lock.unlock() }
        hitCount = 0
        missCount = 0
    }

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        return entries.count
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let fileURL else { return }
        guard let data = try? Data(contentsOf: fileURL) else { return }
        guard let disk = try? JSONDecoder().decode(Disk.self, from: data), disk.version == 1 else { return }
        var restored: [String: Entry] = [:]
        var highest = disk.tick
        for row in disk.entries {
            guard let status = status(kind: row.k, reason: row.r) else { continue }
            restored[row.p] = Entry(size: row.s, modified: row.m, status: status, recency: row.u)
            if row.u > highest {
                highest = row.u
            }
        }
        tick = highest
        entries = restored
    }

    /// Keeps the newest `maxEntries` rows, then drops the oldest until the JSON fits in `maxBytes`.
    private func trimmedData() throws -> Data {
        var ordered: [(String, Entry)] = entries.map { ($0.key, $0.value) }
        ordered.sort { lhs, rhs in
            if lhs.1.recency != rhs.1.recency {
                return lhs.1.recency > rhs.1.recency
            }
            return lhs.0 < rhs.0
        }
        if ordered.count > maxEntries {
            ordered = Array(ordered.prefix(max(0, maxEntries)))
        }
        var data = try encode(ordered)
        while data.count > maxBytes, !ordered.isEmpty {
            ordered.removeLast()
            data = try encode(ordered)
        }
        let keep = Set(ordered.map(\.0))
        if keep.count != entries.count {
            entries = entries.filter { keep.contains($0.key) }
        }
        return data
    }

    private func encode(_ ordered: [(String, Entry)]) throws -> Data {
        let rows = ordered.map { path, entry in
            let coded = kindAndReason(entry.status)
            return Row(p: path, s: entry.size, m: entry.modified, k: coded.kind, r: coded.reason, u: entry.recency)
        }
        let encoder = JSONEncoder()
        return try encoder.encode(Disk(version: 1, tick: tick, entries: rows))
    }

    private func kindAndReason(_ status: CuesStatus) -> (kind: String, reason: String?) {
        switch status {
        case .front:
            return ("front", nil)
        case .end:
            return ("end", nil)
        case .missing:
            return ("missing", nil)
        case .corrupt(let reason):
            return ("corrupt", corruptReasonName(reason))
        case .unreadable:
            return ("unreadable", nil)
        }
    }

    private func status(kind: String, reason: String?) -> CuesStatus? {
        switch kind {
        case "front":
            return .front
        case "end":
            return .end
        case "missing":
            return .missing
        case "corrupt":
            guard let reason, let parsed = corruptReason(named: reason) else { return nil }
            return .corrupt(parsed)
        default:
            return nil
        }
    }

    private func corruptReasonName(_ reason: CuesCorruptReason) -> String {
        switch reason {
        case .dontParse:
            return "dontParse"
        case .cueDoesNotPointToCluster:
            return "cueDoesNotPointToCluster"
        case .cueTimesNotInOrder:
            return "cueTimesNotInOrder"
        case .noVideoTrackCues:
            return "noVideoTrackCues"
        }
    }

    private func corruptReason(named name: String) -> CuesCorruptReason? {
        switch name {
        case "dontParse":
            return .dontParse
        case "cueDoesNotPointToCluster":
            return .cueDoesNotPointToCluster
        case "cueTimesNotInOrder":
            return .cueTimesNotInOrder
        case "noVideoTrackCues":
            return .noVideoTrackCues
        default:
            return nil
        }
    }
}
