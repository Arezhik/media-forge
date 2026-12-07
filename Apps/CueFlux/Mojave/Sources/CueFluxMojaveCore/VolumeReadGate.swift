import Foundation
#if canImport(IOKit)
import IOKit
#endif

/// Where a source file lives. The read gate uses this to decide how many
/// file reads may run on that volume at once.
public enum VolumeKind: String, Sendable, Equatable, Codable, CaseIterable {
    /// Solid-state, or an internal drive when rotational info is missing.
    case ssd
    /// Rotational disk.
    case hdd
    /// A share that is not a local volume (SMB, AFP, NFS, and similar).
    case network
    /// Could not be classified. Treated as a slow volume.
    case unknown
}

/// How many concurrent file reads a volume kind allows.
/// `nil` means unlimited.
public enum VolumeReadSlots {
    public static func count(for kind: VolumeKind) -> Int? {
        switch kind {
        case .ssd:
            return nil
        case .hdd, .network, .unknown:
            return 1
        }
    }

    /// Lowers `requested` when the volume only allows one read.
    /// An unlimited kind keeps `requested` (at least 1).
    public static func capped(_ requested: Int, kind: VolumeKind) -> Int {
        let requested = max(1, requested)
        guard let slots = count(for: kind) else { return requested }
        return min(requested, slots)
    }
}

/// One volume, as the classifier sees it. `key` groups files that share a gate.
public struct VolumeIdentity: Hashable, Sendable, Equatable {
    public var key: String
    public var kind: VolumeKind

    public init(key: String, kind: VolumeKind) {
        self.key = key
        self.kind = kind
    }
}

/// The gate's choice for one volume: kind and how many reads may overlap.
public struct VolumeReadDecision: Equatable, Sendable {
    public var volumeKey: String
    public var kind: VolumeKind
    /// `nil` means unlimited.
    public var slots: Int?

    public init(volumeKey: String, kind: VolumeKind, slots: Int? = nil) {
        self.volumeKey = volumeKey
        self.kind = kind
        self.slots = slots ?? VolumeReadSlots.count(for: kind)
    }

    public init(identity: VolumeIdentity) {
        self.init(volumeKey: identity.key, kind: identity.kind)
    }

    /// One debug-log line. No file name: the volume key, the kind, and the slots.
    public var logLine: String {
        let slotsText = slots.map(String.init) ?? "unlimited"
        return "read gate volume \(volumeKey) kind \(kind.rawValue) slots \(slotsText)"
    }
}

/// Turns a source path into a volume. Apps and tests inject this.
/// The system classifier is the default. Linux returns `unknown`.
public protocol VolumeClassifier: Sendable {
    func classify(_ path: String) -> VolumeIdentity
}

/// Prefix map for tests and for a caller that already knows the volume.
/// The longest matching prefix wins. Anything else is `unknown`.
public struct MapVolumeClassifier: VolumeClassifier, Sendable {
    public struct Entry: Sendable {
        public var prefix: String
        public var identity: VolumeIdentity

        public init(prefix: String, identity: VolumeIdentity) {
            self.prefix = prefix
            self.identity = identity
        }
    }

    public var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    public func classify(_ path: String) -> VolumeIdentity {
        let normalized = VolumePath.normalize(path)
        let ranked = entries.sorted { VolumePath.normalize($0.prefix).count > VolumePath.normalize($1.prefix).count }
        for entry in ranked {
            if VolumePath.matches(path: normalized, prefix: VolumePath.normalize(entry.prefix)) {
                return entry.identity
            }
        }
        return VolumeIdentity(key: VolumePath.fallbackKey(normalized), kind: .unknown)
    }
}

/// macOS: `URLResourceValues` plus an IOKit medium-type lookup when IOKit
/// is present. Linux, and a Mac that cannot see the disk, returns `unknown`.
public struct SystemVolumeClassifier: VolumeClassifier, Sendable {
    public init() {}

    public func classify(_ path: String) -> VolumeIdentity {
        #if os(macOS)
        return MacVolumeProbe.classify(path)
        #else
        return VolumeIdentity(key: VolumePath.fallbackKey(path), kind: .unknown)
        #endif
    }
}

/// One line per volume, in first-seen order. Callers log each line once per batch.
public enum VolumeReadLog {
    public static func decisions(for paths: [String], classifier: any VolumeClassifier) -> [VolumeReadDecision] {
        var seen: Set<String> = []
        var decisions: [VolumeReadDecision] = []
        for path in paths {
            let decision = VolumeReadDecision(identity: classifier.classify(path))
            if seen.insert(decision.volumeKey).inserted {
                decisions.append(decision)
            }
        }
        return decisions
    }

    public static func lines(for paths: [String], classifier: any VolumeClassifier) -> [String] {
        decisions(for: paths, classifier: classifier).map(\.logLine)
    }
}

enum VolumePath {
    static func normalize(_ path: String) -> String {
        var path = path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    static func matches(path: String, prefix: String) -> Bool {
        if path == prefix { return true }
        let boundary = prefix.hasSuffix("/") ? prefix : prefix + "/"
        return path.hasPrefix(boundary)
    }

    /// Parent folder, so files dropped together share a key when the volume is unknown.
    static func fallbackKey(_ path: String) -> String {
        let normalized = normalize(path)
        let parent = URL(fileURLWithPath: normalized).deletingLastPathComponent().path
        if parent.isEmpty || parent == "." { return normalized }
        return parent
    }
}

/// A permit for one file read. `cancel()` drops a waiter without taking the
/// slot the current reader still holds. A read that already holds the slot
/// sees `isCancelled` and must stop; the slot is returned when the body finishes.
public final class VolumePermit: @unchecked Sendable {
    fileprivate let id = UUID()
    private let lock = NSLock()
    private var cancelled = false
    private var onCancel: (@Sendable () -> Void)?

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    public func cancel() {
        lock.lock()
        if cancelled {
            lock.unlock()
            return
        }
        cancelled = true
        let handler = onCancel
        lock.unlock()
        handler?()
    }

    fileprivate func setOnCancel(_ handler: @escaping @Sendable () -> Void) {
        lock.lock()
        if cancelled {
            lock.unlock()
            handler()
            return
        }
        onCancel = handler
        lock.unlock()
    }
}

/// Per-volume read gate. HDD, network, and unknown volumes allow one file read.
/// SSD allows any number. Two volumes never share a semaphore.
public final class VolumeReadGate: @unchecked Sendable {
    /// Logging uses it without taking a slot.
    public let classifier: any VolumeClassifier
    private let lock = NSLock()
    private var semaphores: [String: DispatchSemaphore] = [:]

    public init(classifier: any VolumeClassifier = SystemVolumeClassifier()) {
        self.classifier = classifier
    }

    public func decision(for path: String) -> VolumeReadDecision {
        VolumeReadDecision(identity: classifier.classify(path))
    }

    /// Runs `body` while this path holds a read slot. Blocks the caller.
    /// The slot is given back on success and on a thrown error.
    @discardableResult
    public func withPermit<T>(for path: String, _ body: () throws -> T) rethrows -> T {
        let identity = classifier.classify(path)
        let semaphore = VolumeReadSlots.count(for: identity.kind) == nil ? nil : semaphore(for: identity.key)
        semaphore?.wait()
        defer { semaphore?.signal() }
        return try body()
    }

    private func semaphore(for key: String) -> DispatchSemaphore {
        lock.lock()
        defer { lock.unlock() }
        if let existing = semaphores[key] { return existing }
        let created = DispatchSemaphore(value: 1)
        semaphores[key] = created
        return created
    }
}

#if os(macOS)
enum MacVolumeProbe {
    static func classify(_ path: String) -> VolumeIdentity {
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [
            .volumeIsLocalKey,
            .volumeIsInternalKey,
            .volumeURLKey
        ]
        let values = try? url.resourceValues(forKeys: keys)
        let volumeURL = values?.volume ?? url
        let key = VolumePath.normalize(volumeURL.path)
        if values?.volumeIsLocal == false {
            return VolumeIdentity(key: key, kind: .network)
        }
        if let rotational = RotationalMedium.isRotational(volumeURL: volumeURL) {
            return VolumeIdentity(key: key, kind: rotational ? .hdd : .ssd)
        }
        if values?.volumeIsInternal == true {
            return VolumeIdentity(key: key, kind: .ssd)
        }
        if values?.volumeIsLocal == true || values?.volumeIsInternal == false {
            return VolumeIdentity(key: key, kind: .unknown)
        }
        return VolumeIdentity(key: VolumePath.fallbackKey(path), kind: .unknown)
    }
}

enum RotationalMedium {
    /// `true` rotational, `false` solid-state, `nil` when IOKit or DiskArbitration
    /// cannot see the disk. The caller then uses the URL resource values alone.
    /// `true` when the mounted device reports a rotational medium.
    /// DiskArbitration needs a scheduled run loop, so the BSD name comes from `statfs`.
    static func isRotational(volumeURL: URL) -> Bool? {
        #if canImport(IOKit)
        guard let bsd = bsdName(path: volumeURL.path) else { return nil }
        return mediumType(bsdName: bsd)
        #else
        _ = volumeURL
        return nil
        #endif
    }

    #if canImport(IOKit)
    /// `/dev/disk2s1` becomes `disk2s1`. Network mounts and disk images without a disk node return nil.
    private static func bsdName(path: String) -> String? {
        var stats = statfs()
        guard path.withCString({ statfs($0, &stats) }) == 0 else { return nil }
        // Copy the char tuple out first. Addressing `stats.f_mntfromname` while
        // reading it in the same call is an exclusivity violation on macOS.
        let device = cString(from: stats.f_mntfromname)
        guard device.hasPrefix("/dev/disk") else { return nil }
        let name = String(device.dropFirst("/dev/".count))
        return name.isEmpty ? nil : name
    }

    /// Reads a `statfs` char-array tuple as a C string without an exclusivity violation.
    private static func cString<T>(from field: T) -> String {
        var field = field
        let count = MemoryLayout<T>.size
        return withUnsafePointer(to: &field) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: count) {
                String(cString: $0)
            }
        }
    }

    private static func mediumType(bsdName: String) -> Bool? {
        bsdName.withCString { name in
            guard let matching = IOBSDNameMatching(kIOMasterPortDefault, 0, name) else { return nil }
            let service = IOServiceGetMatchingService(kIOMasterPortDefault, matching)
            if service == IO_OBJECT_NULL { return nil }
            defer { IOObjectRelease(service) }
            return "IOService".withCString { plane in
                guard let property = IORegistryEntrySearchCFProperty(
                    service,
                    plane,
                    "Medium Type" as CFString,
                    kCFAllocatorDefault,
                    IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
                ) else { return nil }
                let value = property as? String
                if value == "Rotational" { return true }
                if value == "Solid State" { return false }
                return nil
            }
        }
    }
    #endif
}
#endif
