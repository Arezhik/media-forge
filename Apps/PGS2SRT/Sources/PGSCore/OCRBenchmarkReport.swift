import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// One cue's recognition timings. The benchmark prints every cue, then drops the first two from the summary.
public struct OCRCueTiming: Equatable, Sendable {
    public var index: Int
    public var prepareNanoseconds: Int64
    public var handoffNanoseconds: Int64
    public var visionNanoseconds: Int64
    public var extractNanoseconds: Int64

    public init(
        index: Int,
        prepareNanoseconds: Int64,
        handoffNanoseconds: Int64,
        visionNanoseconds: Int64,
        extractNanoseconds: Int64
    ) {
        self.index = index
        self.prepareNanoseconds = prepareNanoseconds
        self.handoffNanoseconds = handoffNanoseconds
        self.visionNanoseconds = visionNanoseconds
        self.extractNanoseconds = extractNanoseconds
    }
}

/// Collects cue timings in the order recognition finishes. Benchmark runs are serial, so that is cue order.
public final class OCRBenchmarkCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var cues: [OCRCueTiming] = []

    public init() {}

    public func record(
        prepareNanoseconds: Int64,
        handoffNanoseconds: Int64,
        visionNanoseconds: Int64,
        extractNanoseconds: Int64
    ) {
        lock.lock()
        let index = cues.count + 1
        cues.append(OCRCueTiming(
            index: index,
            prepareNanoseconds: prepareNanoseconds,
            handoffNanoseconds: handoffNanoseconds,
            visionNanoseconds: visionNanoseconds,
            extractNanoseconds: extractNanoseconds
        ))
        lock.unlock()
    }

    public func snapshot() -> [OCRCueTiming] {
        lock.lock()
        let copy = cues
        lock.unlock()
        return copy
    }
}

/// The printed benchmark: one line per cue, then the summary and one chip line.
///
/// The summary's cue count is every cue. The median uses the cues after the first two.
/// Timings only. This text never includes recognized subtitle text.
public struct OCRBenchmarkReport: Equatable, Sendable {
    public var cues: [OCRCueTiming]
    public var peakRSSBytes: UInt64
    public var chip: String

    public init(cues: [OCRCueTiming], peakRSSBytes: UInt64, chip: String) {
        self.cues = cues
        self.peakRSSBytes = peakRSSBytes
        self.chip = chip
    }

    /// Cues that count toward the median. The printed cue lines still include the warmup pair.
    public var keptCues: [OCRCueTiming] {
        Array(cues.dropFirst(2))
    }

    public var medianVisionNanoseconds: Int64? {
        let samples = keptCues.map(\.visionNanoseconds)
        guard !samples.isEmpty else { return nil }
        return Self.median(samples)
    }

    public func rendered() -> String {
        var lines: [String] = []
        lines.reserveCapacity(cues.count + 2)
        for cue in cues {
            lines.append(
                "cue \(cue.index) prepare=\(Self.format(cue.prepareNanoseconds)) handoff=\(Self.format(cue.handoffNanoseconds)) vision=\(Self.format(cue.visionNanoseconds)) extract=\(Self.format(cue.extractNanoseconds))"
            )
        }
        let median: String
        if let medianVisionNanoseconds {
            median = Self.format(medianVisionNanoseconds)
        } else {
            median = "n/a"
        }
        let chipLine = chip.trimmingCharacters(in: .whitespacesAndNewlines)
        let chipText = chipLine.isEmpty ? "unavailable" : chipLine
        lines.append("summary cues=\(cues.count) medianVision=\(median) peakRSS=\(peakRSSBytes)")
        lines.append("chip \(chipText)")
        return lines.joined(separator: "\n") + "\n"
    }

    static func median(_ values: [Int64]) -> Int64 {
        let sorted = values.sorted()
        let count = sorted.count
        if count % 2 == 1 {
            return sorted[count / 2]
        }
        let upper = sorted[count / 2]
        let lower = sorted[count / 2 - 1]
        return (lower &+ upper) / 2
    }

    /// Locale-stable milliseconds, three digits after the decimal point.
    static func format(_ nanoseconds: Int64) -> String {
        let negative = nanoseconds < 0
        let magnitude = negative ? -nanoseconds : nanoseconds
        let millis = magnitude / 1_000_000
        let fraction = (magnitude % 1_000_000) / 1_000
        let sign = negative ? "-" : ""
        return "\(sign)\(millis).\(Self.threeDigits(fraction))ms"
    }

    private static func threeDigits(_ value: Int64) -> String {
        let digits = String(value)
        if digits.count >= 3 { return digits }
        return String(repeating: "0", count: 3 - digits.count) + digits
    }
}

/// Peak resident memory for the benchmark summary.
public enum ProcessResidentMemory {
    public static func peakBytes() -> UInt64 {
        #if os(Linux)
        return linuxHighWater()
        #elseif canImport(Darwin)
        return darwinPeak()
        #else
        return 0
        #endif
    }

    #if os(Linux)
    private static func linuxHighWater() -> UInt64 {
        guard let text = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else {
            return 0
        }
        for line in text.split(separator: "\n") {
            guard line.hasPrefix("VmHWM:") else { continue }
            let digits = line.split(whereSeparator: { !$0.isNumber })
            if let first = digits.first, let kilobytes = UInt64(first) {
                return kilobytes * 1024
            }
        }
        return 0
    }
    #endif

    #if canImport(Darwin) && !os(Linux)
    private static func darwinPeak() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return UInt64(info.resident_size_peak)
    }
    #endif
}
