import Foundation

/// Auto or a manual worker count. Missing settings stay on Auto.
public enum ParallelScalingMode: String, Equatable, Sendable {
    case auto
    case manual
}

/// Inputs for the parallel-worker plan. Linux tests pass a fake core count.
public struct ParallelWorkRequest: Equatable, Sendable {
    public var parallelCues: Bool
    public var cuesMode: ParallelScalingMode
    public var cuesManualCount: Int
    public var parallelFiles: Bool
    public var filesMode: ParallelScalingMode
    public var filesManualCount: Int
    /// Settings › Recognition, or the CLI `--jobs` value, when Parallel cues is off.
    public var recognitionConcurrency: Int
    /// `hw.perflevel0.physicalcpu` when that is greater than 0, otherwise the active processor count.
    public var probedCores: Int
    /// `--benchmark` forces one picture and one file.
    public var forcesSerial: Bool

    public init(
        parallelCues: Bool,
        cuesMode: ParallelScalingMode = .auto,
        cuesManualCount: Int = ConversionPreferences.defaultParallelCuesCount,
        parallelFiles: Bool,
        filesMode: ParallelScalingMode = .auto,
        filesManualCount: Int = ConversionPreferences.defaultParallelFilesCount,
        recognitionConcurrency: Int,
        probedCores: Int,
        forcesSerial: Bool = false
    ) {
        self.parallelCues = parallelCues
        self.cuesMode = cuesMode
        self.cuesManualCount = cuesManualCount
        self.parallelFiles = parallelFiles
        self.filesMode = filesMode
        self.filesManualCount = filesManualCount
        self.recognitionConcurrency = recognitionConcurrency
        self.probedCores = probedCores
        self.forcesSerial = forcesSerial
    }
}

/// How many cue and file workers a run may use, and the Vision pass cap.
///
/// With both parallel flags off, cue workers stay on the Recognition count and
/// files stay one at a time. Metal is ignored only while a parallel flag is on.
public struct ParallelWorkPlan: Equatable, Sendable {
    public var cueWorkers: Int
    public var fileWorkers: Int
    public var inFlightCap: Int
    public var probedCores: Int
    public var ignoresMetal: Bool

    public init(
        cueWorkers: Int,
        fileWorkers: Int,
        inFlightCap: Int,
        probedCores: Int,
        ignoresMetal: Bool
    ) {
        self.cueWorkers = cueWorkers
        self.fileWorkers = fileWorkers
        self.inFlightCap = inFlightCap
        self.probedCores = probedCores
        self.ignoresMetal = ignoresMetal
    }

    /// Pictures in flight across the files that are converting together.
    public var inFlightPasses: Int { cueWorkers * fileWorkers }

    /// Footer and debug-log phrase. One file reads as “4 pictures at a time”.
    /// Several files read as “3 files × 4 pictures”.
    public var workloadSummary: String {
        if fileWorkers <= 1 {
            return cueWorkers == 1 ? "1 picture at a time" : "\(cueWorkers) pictures at a time"
        }
        let fileWord = fileWorkers == 1 ? "file" : "files"
        let pictureWord = cueWorkers == 1 ? "picture" : "pictures"
        return "\(fileWorkers) \(fileWord) × \(cueWorkers) \(pictureWord)"
    }

    public static func resolve(_ request: ParallelWorkRequest) -> ParallelWorkPlan {
        let cores = max(1, request.probedCores)
        let cap = min(12, max(8, cores))
        var cues = cueWorkers(request, cores: cores)
        var files = fileWorkers(request, cores: cores)
        if request.parallelFiles && !request.forcesSerial {
            while files > 2 && files * cues > cap {
                files -= 1
            }
            while cues > 1 && files * cues > cap {
                cues -= 1
            }
        }
        if request.forcesSerial {
            cues = 1
            files = 1
        }
        return ParallelWorkPlan(
            cueWorkers: cues,
            fileWorkers: files,
            inFlightCap: cap,
            probedCores: cores,
            ignoresMetal: request.parallelCues || request.parallelFiles
        )
    }

    /// `min(6, max(4, P / 2 + 2))`. 4 cores → 4, 6 → 5, 8 or more → 6.
    public static func autoCueWorkers(probedCores: Int) -> Int {
        let cores = max(1, probedCores)
        return min(6, max(4, cores / 2 + 2))
    }

    /// `min(4, max(2, (P + 3) / 4))`. 4–8 cores → 2, 9–12 → 3, 13 or more → 4.
    public static func autoFileWorkers(probedCores: Int) -> Int {
        let cores = max(1, probedCores)
        return min(4, max(2, (cores + 3) / 4))
    }

    /// Settings › Experimental Auto choice for Parallel cues. `Auto (N on this Mac)`.
    public static func autoCueWorkersLabel(probedCores: Int) -> String {
        "Auto (\(autoCueWorkers(probedCores: probedCores)) on this Mac)"
    }

    /// Settings › Experimental Auto choice for Parallel files.
    ///
    /// The number is the file count this Mac will actually use. When Parallel cues
    /// is off, Recognition can lower that count, and the label shows the lowered
    /// number (`Auto (3 on this Mac)`). When Parallel cues is on and the cap lowers
    /// the Auto file count, the label keeps the uncapped Auto number and adds
    /// ` (capped to N with Parallel cues on)`.
    public static func autoFileWorkersLabel(
        probedCores: Int,
        parallelCues: Bool,
        recognitionConcurrency: Int = ConversionPreferences.defaultConcurrency
    ) -> String {
        let auto = autoFileWorkers(probedCores: probedCores)
        let capped = resolve(
            ParallelWorkRequest(
                parallelCues: parallelCues,
                parallelFiles: true,
                recognitionConcurrency: recognitionConcurrency,
                probedCores: probedCores
            )
        ).fileWorkers
        if parallelCues {
            let base = "Auto (\(auto) on this Mac)"
            guard capped < auto else { return base }
            return "\(base) (capped to \(capped) with Parallel cues on)"
        }
        return "Auto (\(capped) on this Mac)"
    }

    private static func cueWorkers(_ request: ParallelWorkRequest, cores: Int) -> Int {
        guard request.parallelCues else {
            return max(1, request.recognitionConcurrency)
        }
        switch request.cuesMode {
        case .auto:
            return autoCueWorkers(probedCores: cores)
        case .manual:
            return min(32, max(1, request.cuesManualCount))
        }
    }

    private static func fileWorkers(_ request: ParallelWorkRequest, cores: Int) -> Int {
        guard request.parallelFiles else { return 1 }
        switch request.filesMode {
        case .auto:
            return autoFileWorkers(probedCores: cores)
        case .manual:
            return min(4, max(1, request.filesManualCount))
        }
    }
}

/// Performance-core count for Auto. Tests do not need this; they pass a fake count into the plan.
public enum MachineCoreProbe {
    /// `hw.perflevel0.physicalcpu` when it is greater than 0, otherwise the active processor count.
    public static func performanceCores() -> Int {
        #if canImport(Darwin)
        if let value = sysctlInt("hw.perflevel0.physicalcpu"), value > 0 {
            return value
        }
        #endif
        return max(1, ProcessInfo.processInfo.activeProcessorCount)
    }

    /// `hw.perflevel1.physicalcpu`. Nil when the key is missing. The count is not invented.
    public static func efficiencyCores() -> Int? {
        #if canImport(Darwin)
        return sysctlInt("hw.perflevel1.physicalcpu")
        #else
        return nil
        #endif
    }

    /// `hw.model`, or "unavailable" when the key is missing.
    public static func modelIdentifier() -> String {
        #if canImport(Darwin)
        return sysctlString("hw.model") ?? "unavailable"
        #else
        return "unavailable"
        #endif
    }

    /// `hw.machine`, or "unavailable" when the key is missing.
    public static func machineIdentifier() -> String {
        #if canImport(Darwin)
        return sysctlString("hw.machine") ?? "unavailable"
        #else
        return "unavailable"
        #endif
    }

    #if canImport(Darwin)
    static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let result = sysctlbyname(name, &value, &size, nil, 0)
        guard result == 0 else { return nil }
        return Int(value)
    }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        if sysctlbyname(name, nil, &size, nil, 0) != 0 || size <= 1 {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        let status = buffer.withUnsafeMutableBufferPointer { pointer -> Int32 in
            guard let base = pointer.baseAddress else { return -1 }
            return sysctlbyname(name, base, &size, nil, 0)
        }
        guard status == 0 else { return nil }
        return String(cString: buffer)
    }
    #endif
}
