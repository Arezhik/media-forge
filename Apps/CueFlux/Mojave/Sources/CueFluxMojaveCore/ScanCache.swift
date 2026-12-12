import Foundation

/// In-memory and on-disk cache of cue inspection results, keyed by path plus size and modification time.
///
/// The file is loaded on the first lookup, store, or save. `fileURL == nil` keeps the cache in memory and `save()` does nothing.
/// All stored state is guarded by `lock`. A cache failure never affects a scan.
public final class ScanCache: @unchecked Sendable {
    private struct Entry {
        var size: Int64
        var modified: TimeInterval
        var status: CuesStatus
        var tick: Int
    }

    private let fileURL: URL?
    private let maxEntries: Int
    private let maxBytes: Int
    private let lock = NSLock()

    private var didLoad = false
    private var entries: [String: Entry] = [:]
    private var tick: Int = 0
    private var hitCount = 0
    private var missCount = 0

    public init(fileURL: URL?, maxEntries: Int = 50_000, maxBytes: Int = 10_000_000) {
        self.fileURL = fileURL
        self.maxEntries = max(0, maxEntries)
        self.maxBytes = max(0, maxBytes)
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

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    public func resetCounters() {
        lock.lock()
        defer { lock.unlock() }
        hitCount = 0
        missCount = 0
    }

    /// Returns a cached status when path, size, and modification time all match.
    /// A nil modification time, an unknown path, or a size or time mismatch is a miss.
    public func lookup(path: String, size: Int64, modified: Date?) -> CuesStatus? {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        guard let modified else {
            missCount += 1
            return nil
        }
        guard var entry = entries[path] else {
            missCount += 1
            return nil
        }
        guard entry.size == size, entry.modified == modified.timeIntervalSince1970 else {
            missCount += 1
            return nil
        }
        tick += 1
        entry.tick = tick
        entries[path] = entry
        hitCount += 1
        return entry.status
    }

    /// Inserts or replaces an entry. Ignored when `modified` is nil or `status` is `.unreadable`.
    public func store(path: String, size: Int64, modified: Date?, status: CuesStatus) {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        guard let modified else { return }
        switch status {
        case .unreadable:
            return
        case .front, .end, .missing, .corrupt:
            break
        }
        tick += 1
        entries[path] = Entry(
            size: size,
            modified: modified.timeIntervalSince1970,
            status: status,
            tick: tick
        )
    }

    /// Drops least-recently-used entries to the configured limits and writes the JSON file atomically.
    /// Errors are ignored. Does nothing when there is no file URL.
    public func save() {
        lock.lock()
        defer { lock.unlock() }
        guard let fileURL else { return }
        loadIfNeeded()
        trimToLimits()
        guard let data = encodedData() else { return }
        let parent = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: nil)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // A cache write failure must not affect the scan that triggered it.
        }
    }

    private func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        guard let fileURL else { return }
        guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else { return }
        guard let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let root = object as? [String: Any] else {
            return
        }
        guard jsonInt(root["version"]) == 1 else { return }
        let headerTick = jsonInt(root["tick"]) ?? 0
        guard let rawEntries = root["entries"] as? [Any] else {
            tick = headerTick
            return
        }
        var loaded: [String: Entry] = [:]
        var maxTick = headerTick
        for item in rawEntries {
            guard let row = item as? [String: Any],
                  let path = row["p"] as? String,
                  let size = jsonInt64(row["s"]),
                  let modified = jsonDouble(row["m"]),
                  let kind = row["k"] as? String,
                  let use = jsonInt(row["u"]),
                  let status = Self.status(kind: kind, reason: jsonString(row["r"])) else {
                continue
            }
            loaded[path] = Entry(size: size, modified: modified, status: status, tick: use)
            if use > maxTick {
                maxTick = use
            }
        }
        entries = loaded
        tick = maxTick
    }

    private func trimToLimits() {
        if entries.count > maxEntries {
            let overflow = entries.count - maxEntries
            let oldest = entries.sorted { $0.value.tick < $1.value.tick }.prefix(overflow)
            for (path, _) in oldest {
                entries.removeValue(forKey: path)
            }
        }
        guard var data = encodedData() else { return }
        while data.count > maxBytes && !entries.isEmpty {
            guard let oldest = entries.min(by: { $0.value.tick < $1.value.tick }) else { break }
            entries.removeValue(forKey: oldest.key)
            guard let next = encodedData() else { break }
            data = next
        }
    }

    private func encodedData() -> Data? {
        let rows: [[String: Any]] = entries
            .sorted { $0.value.tick < $1.value.tick }
            .compactMap { path, entry in
                guard let fields = Self.storedFields(for: entry.status) else { return nil }
                let reason: Any = fields.reason ?? NSNull()
                return [
                    "p": path,
                    "s": NSNumber(value: entry.size),
                    "m": NSNumber(value: entry.modified),
                    "k": fields.kind,
                    "r": reason,
                    "u": NSNumber(value: entry.tick),
                ]
            }
        let payload: [String: Any] = [
            "version": NSNumber(value: 1),
            "tick": NSNumber(value: tick),
            "entries": rows,
        ]
        return try? JSONSerialization.data(withJSONObject: payload, options: [])
    }

    private static func storedFields(for status: CuesStatus) -> (kind: String, reason: String?)? {
        switch status {
        case .front:
            return ("front", nil)
        case .end:
            return ("end", nil)
        case .missing:
            return ("missing", nil)
        case .corrupt(let reason):
            return ("corrupt", name(of: reason))
        case .unreadable:
            return nil
        }
    }

    private static func status(kind: String, reason: String?) -> CuesStatus? {
        switch kind {
        case "front":
            return .front
        case "end":
            return .end
        case "missing":
            return .missing
        case "corrupt":
            guard let reason, let value = corruptReason(named: reason) else { return nil }
            return .corrupt(value)
        default:
            return nil
        }
    }

    private static func name(of reason: CuesCorruptReason) -> String {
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

    private static func corruptReason(named name: String) -> CuesCorruptReason? {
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

    private func jsonInt(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }

    private func jsonInt64(_ value: Any?) -> Int64? {
        if let number = value as? Int64 { return number }
        if let number = value as? Int { return Int64(number) }
        if let number = value as? NSNumber { return number.int64Value }
        return nil
    }

    private func jsonDouble(_ value: Any?) -> Double? {
        if let number = value as? Double { return number }
        if let number = value as? NSNumber { return number.doubleValue }
        return nil
    }

    private func jsonString(_ value: Any?) -> String? {
        if value == nil || value is NSNull { return nil }
        return value as? String
    }
}
