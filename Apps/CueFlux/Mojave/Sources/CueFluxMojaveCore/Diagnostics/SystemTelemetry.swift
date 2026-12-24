import Foundation

/// One volume the current scan or optimize run is using.
public struct TelemetryVolumeRef: Equatable, Sendable {
    public var name: String
    public var path: String

    public init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

/// Free space and mount state for one volume, as the sampler should print it.
public struct TelemetryVolumeReading: Equatable, Sendable {
    public var name: String
    public var freeBytes: Int64?
    public var mounted: Bool

    public init(name: String, freeBytes: Int64?, mounted: Bool) {
        self.name = name
        self.freeBytes = freeBytes
        self.mounted = mounted
    }
}

/// One background sample. Nil fields are printed as "unavailable".
public struct TelemetryReading: Equatable, Sendable {
    public var residentBytes: Int64?
    public var footprintBytes: Int64?
    public var bytesRead: Int64?
    public var bytesWritten: Int64?
    public var volumes: [TelemetryVolumeReading]

    public init(
        residentBytes: Int64?,
        footprintBytes: Int64?,
        bytesRead: Int64?,
        bytesWritten: Int64?,
        volumes: [TelemetryVolumeReading]
    ) {
        self.residentBytes = residentBytes
        self.footprintBytes = footprintBytes
        self.bytesRead = bytesRead
        self.bytesWritten = bytesWritten
        self.volumes = volumes
    }
}

/// Short debug-log lines. No paths and no file names.
public enum TelemetryLine {
    public static let goingToSleep = "Mac going to sleep"
    public static let woke = "Mac woke"
    public static let screenSleep = "Screen going to sleep"
    public static let screenWake = "Screen woke"
    public static let memoryPressureUnavailable = "Memory pressure unavailable"

    public static func sample(_ reading: TelemetryReading) -> String {
        var parts = [
            "resident \(megabytes(reading.residentBytes))",
            "footprint \(megabytes(reading.footprintBytes))",
            "read \(megabytes(reading.bytesRead))",
            "wrote \(megabytes(reading.bytesWritten))",
        ]
        for volume in reading.volumes {
            let state = volume.mounted ? "mounted" : "unmounted"
            parts.append("\(volume.name) free \(megabytes(volume.freeBytes)) \(state)")
        }
        return "Telemetry " + parts.joined(separator: ", ")
    }

    public static func memoryPhrase(_ reading: TelemetryReading) -> String {
        return "resident \(megabytes(reading.residentBytes)), footprint \(megabytes(reading.footprintBytes))"
    }

    public static func memoryPressure(_ level: String) -> String {
        return "Memory pressure \(level)"
    }

    public static func volumeMounted(_ name: String) -> String {
        return "Volume mounted \(name)"
    }

    public static func volumeUnmounted(_ name: String) -> String {
        return "Volume unmounted \(name)"
    }

    public static func volumeRenamed(_ name: String) -> String {
        return "Volume renamed \(name)"
    }

    public static func volumeUnreachable(_ name: String) -> String {
        return "Volume \(name) no longer reachable"
    }

    /// Resident and footprint stay in MB. Nil prints "unavailable".
    public static func megabytes(_ bytes: Int64?) -> String {
        guard let bytes else { return "unavailable" }
        let mb = Double(bytes) / 1_048_576.0
        return String(format: "%.1f MB", locale: Locale(identifier: "en_US_POSIX"), mb)
    }
}

public struct TelemetryProbes: Sendable {
    public var read: @Sendable () -> TelemetryReading

    public init(read: @escaping @Sendable () -> TelemetryReading) {
        self.read = read
    }

    public static let live = TelemetryProbes {
        SystemCounters.reading(volumes: SystemTelemetry.shared.trackedVolumes())
    }
}

/// 30 s sampler on a caller-supplied queue, plus sleep, drive, and memory-pressure lines.
///
/// The sampler never reads main-thread model state. The app pushes volume refs and the
/// in-memory activity; this type only reads those snapshots.
public final class SystemTelemetry: @unchecked Sendable {
    public static let shared = SystemTelemetry()

    private let lock = NSLock()
    private var timer: DispatchSourceTimer?
    private var probes = TelemetryProbes.live
    private var record: @Sendable (String, Bool) -> Void = { message, isWarning in
        DebugLog.shared.record(.lifecycle, message, isWarning: isWarning)
    }
    private var tracked: [TelemetryVolumeRef] = []
    private var latestMemory = TelemetryLine.memoryPhrase(
        TelemetryReading(residentBytes: nil, footprintBytes: nil, bytesRead: nil, bytesWritten: nil, volumes: [])
    )
    private var unreachableLogged: Set<String> = []
    private var lastPressure: String?
    private var pressureUnavailableLogged = false
    #if os(macOS)
    private var pressureSource: DispatchSourceMemoryPressure?
    #endif

    public init() {}

    /// Samples once now, then every `interval` seconds, on `queue`.
    public func start(
        queue: DispatchQueue,
        interval: TimeInterval = 30,
        probes: TelemetryProbes = .live,
        record: @escaping @Sendable (String, Bool) -> Void
    ) {
        lock.lock()
        self.probes = probes
        self.record = record
        let existing = timer
        timer = nil
        lock.unlock()
        existing?.cancel()

        let source = DispatchSource.makeTimerSource(queue: queue)
        // First fire is the launch sample. Later fires stay on this queue, including while the main queue is blocked.
        source.schedule(deadline: .now(), repeating: interval)
        source.setEventHandler { [weak self] in
            self?.sample()
        }
        lock.lock()
        timer = source
        lock.unlock()
        source.resume()
    }

    public func stop() {
        lock.lock()
        let existing = timer
        timer = nil
        #if os(macOS)
        let pressure = pressureSource
        pressureSource = nil
        #endif
        lock.unlock()
        existing?.cancel()
        #if os(macOS)
        pressure?.cancel()
        #endif
    }

    public func setTrackedVolumes(_ volumes: [TelemetryVolumeRef]) {
        lock.lock()
        tracked = volumes
        lock.unlock()
    }

    public func trackedVolumes() -> [TelemetryVolumeRef] {
        lock.lock()
        defer { lock.unlock() }
        return tracked
    }

    public func latestMemoryPhrase() -> String {
        lock.lock()
        defer { lock.unlock() }
        return latestMemory
    }

    public func noteGoingToSleep() {
        emit(TelemetryLine.goingToSleep, isWarning: false)
    }

    public func noteWoke() {
        emit(TelemetryLine.woke, isWarning: false)
    }

    public func noteScreenSleep() {
        emit(TelemetryLine.screenSleep, isWarning: false)
    }

    public func noteScreenWake() {
        emit(TelemetryLine.screenWake, isWarning: false)
    }

    public func noteVolumeMounted(_ name: String) {
        clearUnreachable(name)
        emit(TelemetryLine.volumeMounted(name), isWarning: false)
    }

    public func noteVolumeUnmounted(_ name: String) {
        emit(TelemetryLine.volumeUnmounted(name), isWarning: true)
        if trackedVolumes().contains(where: { $0.name == name }) {
            noteUnreachable(name)
        }
    }

    public func noteVolumeRenamed(_ name: String) {
        emit(TelemetryLine.volumeRenamed(name), isWarning: false)
    }

    /// Logs warning or critical only when the level changes.
    public func noteMemoryPressure(_ level: String) {
        lock.lock()
        let previous = lastPressure
        lastPressure = level
        lock.unlock()
        if previous == level { return }
        emit(TelemetryLine.memoryPressure(level), isWarning: true)
    }

    public func noteMemoryPressureUnavailable() {
        lock.lock()
        if pressureUnavailableLogged {
            lock.unlock()
            return
        }
        pressureUnavailableLogged = true
        lock.unlock()
        emit(TelemetryLine.memoryPressureUnavailable, isWarning: true)
    }

    /// Starts the memory-pressure source on `queue`. Logs "unavailable" once if the source cannot be created.
    public func installMemoryPressureSource(on queue: DispatchQueue) {
        #if os(macOS)
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: queue)
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else { return }
            let data = source.data
            if data.contains(.critical) {
                self.noteMemoryPressure("critical")
            } else if data.contains(.warning) {
                self.noteMemoryPressure("warning")
            }
        }
        lock.lock()
        pressureSource = source
        lock.unlock()
        source.resume()
        #else
        noteMemoryPressureUnavailable()
        #endif
    }

    private func sample() {
        let reading = currentProbes().read()
        lock.lock()
        latestMemory = TelemetryLine.memoryPhrase(reading)
        lock.unlock()
        emit(TelemetryLine.sample(reading), isWarning: false)
        for volume in reading.volumes where !volume.mounted {
            noteUnreachable(volume.name)
        }
        for volume in reading.volumes where volume.mounted {
            clearUnreachable(volume.name)
        }
    }

    private func currentProbes() -> TelemetryProbes {
        lock.lock()
        defer { lock.unlock() }
        return probes
    }

    private func noteUnreachable(_ name: String) {
        lock.lock()
        if unreachableLogged.contains(name) {
            lock.unlock()
            return
        }
        unreachableLogged.insert(name)
        lock.unlock()
        emit(TelemetryLine.volumeUnreachable(name), isWarning: true)
    }

    private func clearUnreachable(_ name: String) {
        lock.lock()
        unreachableLogged.remove(name)
        lock.unlock()
    }

    private func emit(_ message: String, isWarning: Bool) {
        lock.lock()
        let record = self.record
        lock.unlock()
        record(message, isWarning)
    }
}

enum SystemCounters {
    static func reading(volumes: [TelemetryVolumeRef]) -> TelemetryReading {
        let memory = self.memory()
        let disk = self.disk()
        return TelemetryReading(
            residentBytes: memory.resident,
            footprintBytes: memory.footprint,
            bytesRead: disk.read,
            bytesWritten: disk.written,
            volumes: volumes.map { volumeReading($0) }
        )
    }

    private static func volumeReading(_ volume: TelemetryVolumeRef) -> TelemetryVolumeReading {
        let mounted = isMounted(path: volume.path)
        let free = mounted ? freeBytes(path: volume.path) : nil
        return TelemetryVolumeReading(name: volume.name, freeBytes: free, mounted: mounted)
    }

    private static func freeBytes(path: String) -> Int64? {
        #if os(macOS)
        return VolumeCapacity.freeBytes(at: URL(fileURLWithPath: path, isDirectory: true))
        #else
        return nil
        #endif
    }

    private static func isMounted(path: String) -> Bool {
        let roots = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: []) ?? []
        let needle = URL(fileURLWithPath: path).standardizedFileURL.path
        for root in roots {
            if root.standardizedFileURL.path == needle { return true }
        }
        return false
    }

    private static func memory() -> (resident: Int64?, footprint: Int64?) {
        #if os(macOS)
        return taskMemory()
        #else
        return (nil, nil)
        #endif
    }

    private static func disk() -> (read: Int64?, written: Int64?) {
        #if os(macOS)
        return processDiskIO()
        #else
        return (nil, nil)
        #endif
    }

    #if os(macOS)
    private static func taskMemory() -> (resident: Int64?, footprint: Int64?) {
        var resident: Int64?
        var footprint: Int64?
        var basic = mach_task_basic_info()
        var basicCount = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let basicResult = withUnsafeMutablePointer(to: &basic) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(basicCount)) { rebound in
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), rebound, &basicCount)
            }
        }
        if basicResult == KERN_SUCCESS {
            resident = Int64(basic.resident_size)
        }
        var vm = task_vm_info_data_t()
        var vmCount = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let vmResult = withUnsafeMutablePointer(to: &vm) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &vmCount)
            }
        }
        if vmResult == KERN_SUCCESS {
            footprint = Int64(vm.phys_footprint)
        }
        return (resident, footprint)
    }

    private static func processDiskIO() -> (read: Int64?, written: Int64?) {
        var info = rusage_info_v4()
        // The C buffer is rusage_info_t * (void **). Xcode 16 imports that as
        // UnsafeMutablePointer<rusage_info_t?>. The storage is still a v4 struct.
        let result = withUnsafeMutablePointer(to: &info) { pointer -> Int32 in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, rebound)
            }
        }
        if result != 0 { return (nil, nil) }
        return (Int64(info.ri_diskio_bytesread), Int64(info.ri_diskio_byteswritten))
    }
    #endif
}

/// In-memory activity for hang lines. The 5 s marker file can stay stale while the main queue is busy.
public final class DiagnosticsActivityMemory: @unchecked Sendable {
    public static let shared = DiagnosticsActivityMemory()

    private let lock = NSLock()
    private var value = ""

    public init() {}

    public func set(_ activity: String) {
        lock.lock()
        value = activity
        lock.unlock()
    }

    public func current() -> String {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

public enum HangActivity {
    /// Memory wins when it has been set. The marker file is only a fallback.
    public static func choose(memory: String, marker: String?) -> String {
        if !memory.isEmpty { return memory }
        if let marker, !marker.isEmpty { return marker }
        return "unknown"
    }

    public static func unresponsive(seconds: Int, activity: String) -> String {
        return "Main queue unresponsive \(seconds) s; activity: \(activity)"
    }

    public static func marker(seconds: Int, activity: String, at stamp: String) -> String {
        return "Main queue unresponsive \(seconds) s at \(stamp); activity: \(activity)\n"
    }
}

/// Failure tag written on the runner thread, so a frozen main queue cannot hide it.
public enum OptimizeFailureNote {
    public static func message(fileName: String, tag: String) -> String {
        return "\(fileName) failed (\(tag))"
    }

    public static func record(fileName: String, tag: String) {
        DebugLog.shared.record(.queue, message(fileName: fileName, tag: tag), isError: true)
    }
}

/// Main-queue lag read from the hang monitor. The heartbeat calls this off the main thread.
public final class LagReadout: @unchecked Sendable {
    public static let shared = LagReadout()

    private let lock = NSLock()
    private var read: @Sendable () -> Double = { 0 }

    public init() {}

    public func install(_ read: @escaping @Sendable () -> Double) {
        lock.lock()
        self.read = read
        lock.unlock()
    }

    public func seconds() -> Double {
        lock.lock()
        let read = self.read
        lock.unlock()
        return read()
    }
}

/// Heartbeat timer on a utility queue. It keeps logging while the main queue is stalled.
public final class HeartbeatPump: @unchecked Sendable {
    private let lock = NSLock()
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "cueflux.heartbeat", qos: .utility)

    public init() {}

    public func start(every seconds: TimeInterval = 5, line: @escaping @Sendable () -> String) {
        stop()
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + seconds, repeating: seconds)
        source.setEventHandler {
            DebugLog.shared.record(.queue, line())
        }
        lock.lock()
        timer = source
        lock.unlock()
        source.resume()
    }

    public func stop() {
        lock.lock()
        let source = timer
        timer = nil
        lock.unlock()
        source?.cancel()
    }
}
