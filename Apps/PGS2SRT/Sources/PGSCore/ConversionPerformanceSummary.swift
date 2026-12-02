import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// Thermal state names. Heat in the log is this state, not a temperature.
public enum ReportedThermalState: String, Equatable, Sendable {
    case nominal
    case fair
    case serious
    case critical
    case unavailable
}

/// Machine facts injected into a summary. A missing core count stays nil.
public struct PerformanceMachineFacts: Equatable, Sendable {
    public var model: String
    public var machine: String
    public var performanceCores: Int?
    public var efficiencyCores: Int?
    public var physicalMemoryBytes: UInt64

    public init(
        model: String,
        machine: String,
        performanceCores: Int?,
        efficiencyCores: Int?,
        physicalMemoryBytes: UInt64
    ) {
        self.model = model
        self.machine = machine
        self.performanceCores = performanceCores
        self.efficiencyCores = efficiencyCores
        self.physicalMemoryBytes = physicalMemoryBytes
    }
}

/// One converted file inside a run. Wall time is the whole file, not one picture.
public struct FilePerformanceTiming: Equatable, Sendable {
    public var wallSeconds: Double
    public var cueCount: Int
    public var cueOCRSeconds: [Double]

    public init(wallSeconds: Double, cueCount: Int, cueOCRSeconds: [Double] = []) {
        self.wallSeconds = wallSeconds
        self.cueCount = cueCount
        self.cueOCRSeconds = cueOCRSeconds
    }
}

/// One performance summary. The text never includes recognized subtitle text.
public struct ConversionPerformanceSummary: Equatable, Sendable {
    public var machine: PerformanceMachineFacts
    public var parallelCues: Bool
    public var parallelFiles: Bool
    public var cueWorkers: Int
    public var fileWorkers: Int
    public var inFlightCap: Int
    public var files: [FilePerformanceTiming]
    public var sampleCount: Int
    public var peakFootprintBytes: UInt64
    public var cpuUserSeconds: Double
    public var cpuSystemSeconds: Double
    public var thermalStart: ReportedThermalState
    public var thermalEnd: ReportedThermalState
    public var seriousSeconds: Double
    public var criticalSeconds: Double
    public var lowPowerStart: Bool
    public var lowPowerEnd: Bool

    public init(
        machine: PerformanceMachineFacts,
        parallelCues: Bool,
        parallelFiles: Bool,
        cueWorkers: Int,
        fileWorkers: Int,
        inFlightCap: Int,
        files: [FilePerformanceTiming],
        sampleCount: Int,
        peakFootprintBytes: UInt64,
        cpuUserSeconds: Double,
        cpuSystemSeconds: Double,
        thermalStart: ReportedThermalState,
        thermalEnd: ReportedThermalState,
        seriousSeconds: Double,
        criticalSeconds: Double,
        lowPowerStart: Bool,
        lowPowerEnd: Bool
    ) {
        self.machine = machine
        self.parallelCues = parallelCues
        self.parallelFiles = parallelFiles
        self.cueWorkers = cueWorkers
        self.fileWorkers = fileWorkers
        self.inFlightCap = inFlightCap
        self.files = files
        self.sampleCount = sampleCount
        self.peakFootprintBytes = peakFootprintBytes
        self.cpuUserSeconds = cpuUserSeconds
        self.cpuSystemSeconds = cpuSystemSeconds
        self.thermalStart = thermalStart
        self.thermalEnd = thermalEnd
        self.seriousSeconds = seriousSeconds
        self.criticalSeconds = criticalSeconds
        self.lowPowerStart = lowPowerStart
        self.lowPowerEnd = lowPowerEnd
    }

    /// Median of the per-cue OCR samples. Even counts use the mean of the two middle values.
    public static func median(_ values: [Double]) -> Double? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[middle]
        }
        return (sorted[middle - 1] + sorted[middle]) / 2
    }

    /// Nearest-rank percentile. `p` is 0...1. The rank is `ceil(p * count)`.
    public static func percentile(_ values: [Double], p: Double) -> Double? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let rank = Int((p * Double(sorted.count)).rounded(.up))
        let index = min(sorted.count - 1, max(0, rank - 1))
        return sorted[index]
    }

    /// Seconds spent in `state` from the first event through `end`.
    public static func seconds(
        in state: ReportedThermalState,
        events: [(state: ReportedThermalState, time: Date)],
        until end: Date
    ) -> Double {
        guard !events.isEmpty else { return 0 }
        var total = 0.0
        for index in events.indices {
            let next = index + 1 < events.count ? events[index + 1].time : end
            guard events[index].state == state else { continue }
            total += max(0, next.timeIntervalSince(events[index].time))
        }
        return total
    }

    public func rendered() -> String {
        let cueSamples = files.flatMap(\.cueOCRSeconds)
        var lines: [String] = []
        lines.append("performance summary")
        lines.append("model \(machine.model) machine \(machine.machine)")
        lines.append(
            "performance cores \(Self.cores(machine.performanceCores)) efficiency cores \(Self.cores(machine.efficiencyCores))"
        )
        lines.append("physical memory \(machine.physicalMemoryBytes)")
        lines.append("parallel cues \(parallelCues ? "on" : "off") parallel files \(parallelFiles ? "on" : "off")")
        lines.append("plan cue workers \(cueWorkers) file workers \(fileWorkers) cap \(inFlightCap)")
        if files.isEmpty {
            lines.append("files 0")
        } else {
            for (index, file) in files.enumerated() {
                lines.append(
                    "file \(index + 1) wall \(Self.seconds(file.wallSeconds, digits: 2)) cues \(file.cueCount)"
                )
            }
        }
        lines.append(
            "cue ocr median \(Self.optionalSeconds(Self.median(cueSamples), digits: 3)) p95 \(Self.optionalSeconds(Self.percentile(cueSamples, p: 0.95), digits: 3))"
        )
        lines.append("samples \(sampleCount) peak phys_footprint \(peakFootprintBytes)")
        lines.append(
            "cpu user \(Self.seconds(cpuUserSeconds, digits: 2)) system \(Self.seconds(cpuSystemSeconds, digits: 2))"
        )
        lines.append(
            "thermal state, not temperature start \(thermalStart.rawValue) end \(thermalEnd.rawValue)"
        )
        lines.append(
            "thermal serious \(Self.seconds(seriousSeconds, digits: 2)) critical \(Self.seconds(criticalSeconds, digits: 2))"
        )
        lines.append("low power start \(lowPowerStart ? "on" : "off") end \(lowPowerEnd ? "on" : "off")")
        return lines.joined(separator: "\n") + "\n"
    }

    private static func cores(_ value: Int?) -> String {
        guard let value else { return "unavailable" }
        return String(value)
    }

    public static func seconds(_ value: Double, digits: Int) -> String {
        let formatted = String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), max(0, value))
        return formatted + "s"
    }

    private static func optionalSeconds(_ value: Double?, digits: Int) -> String {
        guard let value else { return "n/a" }
        return seconds(value, digits: digits)
    }
}

/// One probe reading. Darwin fills this in. Tests pass fixed numbers.
public struct PerformanceProbeSample: Equatable, Sendable {
    public var footprintBytes: UInt64
    public var cpuUserSeconds: Double
    public var cpuSystemSeconds: Double
    public var thermal: ReportedThermalState
    public var lowPower: Bool

    public init(
        footprintBytes: UInt64,
        cpuUserSeconds: Double,
        cpuSystemSeconds: Double,
        thermal: ReportedThermalState,
        lowPower: Bool
    ) {
        self.footprintBytes = footprintBytes
        self.cpuUserSeconds = cpuUserSeconds
        self.cpuSystemSeconds = cpuSystemSeconds
        self.thermal = thermal
        self.lowPower = lowPower
    }
}

/// Closures so the queue and the CLI can sample without a shared class hierarchy.
public struct PerformanceProbeHooks: Sendable {
    public var sample: @Sendable () -> PerformanceProbeSample
    public var facts: @Sendable () -> PerformanceMachineFacts

    public init(
        sample: @escaping @Sendable () -> PerformanceProbeSample,
        facts: @escaping @Sendable () -> PerformanceMachineFacts
    ) {
        self.sample = sample
        self.facts = facts
    }

    public static let unavailable = PerformanceProbeHooks(
        sample: {
            PerformanceProbeSample(
                footprintBytes: 0,
                cpuUserSeconds: 0,
                cpuSystemSeconds: 0,
                thermal: .unavailable,
                lowPower: false
            )
        },
        facts: {
            PerformanceMachineFacts(
                model: "unavailable",
                machine: "unavailable",
                performanceCores: nil,
                efficiencyCores: nil,
                physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory
            )
        }
    )
}

/// Collects injected samples, cue times, and file wall times for one conversion run.
public final class ConversionPerformanceRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var machine = PerformanceMachineFacts(
        model: "unavailable",
        machine: "unavailable",
        performanceCores: nil,
        efficiencyCores: nil,
        physicalMemoryBytes: 0
    )
    private var parallelCues = false
    private var parallelFiles = false
    private var cueWorkers = 1
    private var fileWorkers = 1
    private var inFlightCap = 8
    private var footprints: [UInt64] = []
    private var cpuStart: (user: Double, system: Double)?
    private var cpuLatest: (user: Double, system: Double) = (0, 0)
    private var thermalEvents: [(state: ReportedThermalState, time: Date)] = []
    private var lowPowerStart = false
    private var lowPowerEnd = false
    private var files: [FilePerformanceTiming] = []
    private var cueSeconds: [Double] = []
    private var running = false

    public init() {}

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    public func begin(
        at date: Date,
        sample: PerformanceProbeSample,
        machine: PerformanceMachineFacts,
        parallelCues: Bool,
        parallelFiles: Bool,
        cueWorkers: Int,
        fileWorkers: Int,
        inFlightCap: Int
    ) {
        lock.lock()
        defer { lock.unlock() }
        guard !running else { return }
        running = true
        self.machine = machine
        self.parallelCues = parallelCues
        self.parallelFiles = parallelFiles
        self.cueWorkers = cueWorkers
        self.fileWorkers = fileWorkers
        self.inFlightCap = inFlightCap
        footprints = [sample.footprintBytes]
        cpuStart = (sample.cpuUserSeconds, sample.cpuSystemSeconds)
        cpuLatest = (sample.cpuUserSeconds, sample.cpuSystemSeconds)
        thermalEvents = [(sample.thermal, date)]
        lowPowerStart = sample.lowPower
        lowPowerEnd = sample.lowPower
        files = []
        cueSeconds = []
    }

    public func noteSample(_ sample: PerformanceProbeSample, at date: Date) {
        lock.lock()
        defer { lock.unlock() }
        guard running else { return }
        footprints.append(sample.footprintBytes)
        cpuLatest = (sample.cpuUserSeconds, sample.cpuSystemSeconds)
        if thermalEvents.last?.state != sample.thermal {
            thermalEvents.append((sample.thermal, date))
        }
        lowPowerEnd = sample.lowPower
    }

    public func noteThermal(_ state: ReportedThermalState, at date: Date) {
        lock.lock()
        defer { lock.unlock() }
        guard running else { return }
        if thermalEvents.last?.state != state {
            thermalEvents.append((state, date))
        }
    }

    public func noteLowPower(_ enabled: Bool) {
        lock.lock()
        defer { lock.unlock() }
        guard running else { return }
        lowPowerEnd = enabled
    }

    public func noteCue(_ seconds: Double) {
        lock.lock()
        defer { lock.unlock() }
        guard running else { return }
        cueSeconds.append(max(0, seconds))
    }

    public func noteFile(wallSeconds: Double, cueCount: Int) {
        lock.lock()
        defer { lock.unlock() }
        guard running else { return }
        let cues = cueSeconds
        cueSeconds = []
        files.append(FilePerformanceTiming(wallSeconds: max(0, wallSeconds), cueCount: cueCount, cueOCRSeconds: cues))
    }

    /// Last sample is included. Calling this ends the run.
    public func finish(final sample: PerformanceProbeSample, at date: Date) -> ConversionPerformanceSummary {
        lock.lock()
        if running {
            footprints.append(sample.footprintBytes)
            cpuLatest = (sample.cpuUserSeconds, sample.cpuSystemSeconds)
            if thermalEvents.last?.state != sample.thermal {
                thermalEvents.append((sample.thermal, date))
            }
            lowPowerEnd = sample.lowPower
            running = false
        }
        let summary = snapshotLocked(ended: date)
        lock.unlock()
        return summary
    }

    private func snapshotLocked(ended: Date) -> ConversionPerformanceSummary {
        let startCPU = cpuStart ?? cpuLatest
        let events = thermalEvents
        return ConversionPerformanceSummary(
            machine: machine,
            parallelCues: parallelCues,
            parallelFiles: parallelFiles,
            cueWorkers: cueWorkers,
            fileWorkers: fileWorkers,
            inFlightCap: inFlightCap,
            files: files,
            sampleCount: footprints.count,
            peakFootprintBytes: footprints.max() ?? 0,
            cpuUserSeconds: max(0, cpuLatest.user - startCPU.user),
            cpuSystemSeconds: max(0, cpuLatest.system - startCPU.system),
            thermalStart: events.first?.state ?? .unavailable,
            thermalEnd: events.last?.state ?? .unavailable,
            seriousSeconds: ConversionPerformanceSummary.seconds(in: .serious, events: events, until: ended),
            criticalSeconds: ConversionPerformanceSummary.seconds(in: .critical, events: events, until: ended),
            lowPowerStart: lowPowerStart,
            lowPowerEnd: lowPowerEnd
        )
    }
}

/// Samples on a timer, off the OCR call. Stops when the conversion run ends.
public final class PerformanceWatch: @unchecked Sendable {
    private let recorder = ConversionPerformanceRecorder()
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    private var probe = PerformanceProbeHooks.unavailable
    private var tokens: [NSObjectProtocol] = []

    public init() {}

    public var isRunning: Bool { recorder.isRunning }

    public func start(
        probe: PerformanceProbeHooks,
        interval: TimeInterval = 2,
        parallelCues: Bool,
        parallelFiles: Bool,
        cueWorkers: Int,
        fileWorkers: Int,
        inFlightCap: Int
    ) {
        let sample = probe.sample()
        recorder.begin(
            at: Date(),
            sample: sample,
            machine: probe.facts(),
            parallelCues: parallelCues,
            parallelFiles: parallelFiles,
            cueWorkers: cueWorkers,
            fileWorkers: fileWorkers,
            inFlightCap: inFlightCap
        )
        lock.lock()
        let already = task != nil
        if !already {
            self.probe = probe
        }
        lock.unlock()
        guard !already else { return }
        installObservers()
        let nanos = UInt64(max(0.01, interval) * 1_000_000_000)
        task = Task.detached { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: nanos)
                if Task.isCancelled { break }
                guard let self else { return }
                self.recorder.noteSample(probe.sample(), at: Date())
            }
        }
    }

    public func noteCue(_ seconds: Double) {
        recorder.noteCue(seconds)
    }

    public func noteFile(wallSeconds: Double, cueCount: Int) {
        recorder.noteFile(wallSeconds: wallSeconds, cueCount: cueCount)
    }

    @discardableResult
    public func stop() -> ConversionPerformanceSummary {
        lock.lock()
        let probe = self.probe
        let task = self.task
        self.task = nil
        let tokens = self.tokens
        self.tokens = []
        lock.unlock()
        task?.cancel()
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
        return recorder.finish(final: probe.sample(), at: Date())
    }

    private func installObservers() {
        #if os(macOS)
        let thermal = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.recorder.noteThermal(PerformanceProbes.currentThermal(), at: Date())
        }
        let power = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.recorder.noteLowPower(ProcessInfo.processInfo.isLowPowerModeEnabled)
        }
        lock.lock()
        tokens.append(thermal)
        tokens.append(power)
        lock.unlock()
        #endif
    }
}

public enum PerformanceProbes {
    public static func live() -> PerformanceProbeHooks {
        #if os(macOS)
        return DarwinPerformanceProbe.hooks
        #else
        return .unavailable
        #endif
    }

    #if os(macOS)
    static func currentThermal() -> ReportedThermalState {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .unavailable
        }
    }
    #endif
}

#if os(macOS)
enum DarwinPerformanceProbe {
    static let hooks = PerformanceProbeHooks(
        sample: { sample() },
        facts: { facts() }
    )

    private static func sample() -> PerformanceProbeSample {
        let cpu = cpuTimes()
        return PerformanceProbeSample(
            footprintBytes: physicalFootprint(),
            cpuUserSeconds: cpu.user,
            cpuSystemSeconds: cpu.system,
            thermal: PerformanceProbes.currentThermal(),
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
    }

    private static func facts() -> PerformanceMachineFacts {
        PerformanceMachineFacts(
            model: MachineCoreProbe.modelIdentifier(),
            machine: MachineCoreProbe.machineIdentifier(),
            performanceCores: MachineCoreProbe.performanceCores(),
            efficiencyCores: MachineCoreProbe.efficiencyCores(),
            physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory
        )
    }

    /// `phys_footprint` from `TASK_VM_INFO`. This is the periodic and peak figure.
    private static func physicalFootprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return info.phys_footprint
    }

    private static func cpuTimes() -> (user: Double, system: Double) {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return (0, 0) }
        return (seconds(usage.ru_utime), seconds(usage.ru_stime))
    }

    private static func seconds(_ time: timeval) -> Double {
        Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000
    }
}
#endif
