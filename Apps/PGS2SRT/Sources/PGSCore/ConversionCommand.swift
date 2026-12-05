import Foundation

/// One input file and the `.srt` path written for it.
public struct ConversionCommandInput: Equatable, Sendable {
    public var inputPath: String
    public var outputPath: String

    public init(inputPath: String, outputPath: String) {
        self.inputPath = inputPath
        self.outputPath = outputPath
    }
}

/// `--parallel-cues` and `--parallel-files`. Absent means the flag was not passed.
public enum ParallelDegree: Equatable, Sendable {
    case auto
    case count(Int)
}

/// Arguments for the `pgs2srt` command. Parsing lives here so it can be tested
/// without a Mac. The command itself calls Apple Vision and only converts on macOS.
public struct ConversionCommand: Equatable, Sendable {
    public var inputPath: String
    public var outputPath: String
    /// Every file this command converts. Without `--parallel-files` this is one input.
    public var inputs: [ConversionCommandInput]
    public var languages: [String]
    public var jobs: Int
    /// Experimental. Wrap leaning lines in `<i>`. Off unless `--italics` is passed.
    public var italics: Bool
    /// When false, an empty first pass is not read again. On unless `--no-retry` is passed.
    public var retryIfNoText: Bool
    /// `automatic` unless `--compute` says otherwise. This does not change the app's Settings default.
    public var compute: OCRComputeRoute
    /// `cgimage` unless `--handoff` says otherwise.
    public var handoff: OCRHandoff
    /// When true, pictures are read one at a time and timings are printed. `jobs` is still stored.
    public var benchmark: Bool
    /// Nil keeps cue workers on `--jobs`. `auto` or a count replaces that for the run.
    public var parallelCues: ParallelDegree?
    /// Nil keeps one file at a time and the optional output path. Set means every positional is an input.
    public var parallelFiles: ParallelDegree?

    /// Pictures read at once. `--benchmark` forces 1 and does not change `jobs`.
    /// Parallel cues uses the real core count. Pass `resolvedPlan(probedCores:)` when the count is known.
    public var runLimit: Int {
        resolvedPlan(probedCores: MachineCoreProbe.performanceCores()).cueWorkers
    }

    public init(
        inputPath: String,
        outputPath: String,
        languages: [String],
        jobs: Int,
        italics: Bool,
        retryIfNoText: Bool = true,
        compute: OCRComputeRoute = .automatic,
        handoff: OCRHandoff = .cgimage,
        benchmark: Bool = false,
        parallelCues: ParallelDegree? = nil,
        parallelFiles: ParallelDegree? = nil,
        inputs: [ConversionCommandInput]? = nil
    ) {
        self.inputPath = inputPath
        self.outputPath = outputPath
        self.languages = languages
        self.jobs = jobs
        self.italics = italics
        self.retryIfNoText = retryIfNoText
        self.compute = compute
        self.handoff = handoff
        self.benchmark = benchmark
        self.parallelCues = parallelCues
        self.parallelFiles = parallelFiles
        self.inputs = inputs ?? [ConversionCommandInput(inputPath: inputPath, outputPath: outputPath)]
    }

    /// Cue and file workers for this command. `probedCores` is the performance-core count.
    public func resolvedPlan(probedCores: Int) -> ParallelWorkPlan {
        let cues = parallelChoice(parallelCues)
        let files = parallelChoice(parallelFiles)
        return ParallelWorkPlan.resolve(
            ParallelWorkRequest(
                parallelCues: parallelCues != nil,
                cuesMode: cues.mode,
                cuesManualCount: cues.count,
                parallelFiles: parallelFiles != nil,
                filesMode: files.mode,
                filesManualCount: files.count,
                recognitionConcurrency: max(1, jobs),
                probedCores: probedCores,
                forcesSerial: benchmark
            )
        )
    }

    /// Metal is dropped for this run when either parallel flag was passed.
    public func effectiveRoute(plan: ParallelWorkPlan) -> OCRRequestRoute {
        if plan.ignoresMetal {
            return .automatic
        }
        return OCRRequestRoute(compute: compute, handoff: handoff)
    }

    public enum ParseOutcome: Equatable, Sendable {
        case help
        case convert(ConversionCommand)
    }

    public static let helpText = """
    pgs2srt — read a Blu-ray PGS .sup file and write an .srt subtitle file

    Usage:
      pgs2srt <input.sup> [output.srt] [--lang <tag>]... [--jobs <n>] [--italics] [--no-retry]
          [--compute <route>] [--handoff <kind>] [--benchmark]
          [--parallel-cues <auto|n>] [--parallel-files <auto|n>]

    The .srt file is written next to the .sup file when you leave out output.srt.
    With --parallel-files, every path is an input and each .srt is written next to its source.
    Text recognition uses Apple Vision and only runs on a Mac.

    Options:
      --lang <tag>   Language to look for, such as en-US or fr-FR. Repeat to add another.
                     Default: en-US
      --jobs <n>     How many subtitle pictures to read at the same time. Default: 4
      --italics      Experimental. Wrap a line that leans to the right in <i> tags.
                     Off by default. Upright Blu-ray type was often marked by mistake.
      --no-retry     Do not read a picture again when the first pass finds no text.
                     A second pass is on by default.
      --compute <route>
                     automatic (default), metal-main, or metal-all.
                     metal-main and metal-all ask Vision to use the GPU.
                     Without a GPU, recognition stays on the automatic path.
                     Ignored while --parallel-cues or --parallel-files is set.
      --handoff <kind>
                     cgimage (default) or ciimage. ciimage needs Metal.
                     Without Metal, the picture is handed off as a CGImage.
                     Ignored while --parallel-cues or --parallel-files is set.
      --parallel-cues <auto|n>
                     Experimental. Off unless this flag is passed.
                     auto uses a conservative count from this Mac's performance cores.
                     n is 1...32 and replaces --jobs for that run.
      --parallel-files <auto|n>
                     Experimental. Off unless this flag is passed.
                     auto converts several files at once, up to a conservative count.
                     n is 1...4. Every remaining path is an input file.
      --benchmark    Read one picture at a time and print timings.
                     The first two cues are left out of the summary.
                     --jobs is stored but does not raise that limit.
                     Forces one picture and one file, then prints performance metrics.
      -h, --help     Show this help
    """

    /// `arguments` is the full command line, including the program name at index 0.
    public static func parse(_ arguments: [String]) throws -> ParseOutcome {
        let args = Array(arguments.dropFirst())
        if args.contains(where: { $0 == "-h" || $0 == "--help" }) {
            return .help
        }
        var positionals: [String] = []
        var languages: [String] = []
        var jobs = 4
        var italics = false
        var retryIfNoText = true
        var compute = OCRComputeRoute.automatic
        var handoff = OCRHandoff.cgimage
        var benchmark = false
        var parallelCues: ParallelDegree?
        var parallelFiles: ParallelDegree?
        var index = 0
        while index < args.count {
            let argument = args[index]
            if argument == "--italics" {
                italics = true
            } else if argument == "--no-retry" {
                retryIfNoText = false
            } else if argument == "--benchmark" {
                benchmark = true
            } else if argument == "--compute" {
                index += 1
                guard index < args.count else { throw ConversionCommandError.missingCompute }
                compute = try computeRoute(args[index])
            } else if argument.hasPrefix("--compute=") {
                compute = try computeRoute(String(argument.dropFirst("--compute=".count)))
            } else if argument == "--handoff" {
                index += 1
                guard index < args.count else { throw ConversionCommandError.missingHandoff }
                handoff = try handoffKind(args[index])
            } else if argument.hasPrefix("--handoff=") {
                handoff = try handoffKind(String(argument.dropFirst("--handoff=".count)))
            } else if argument == "--lang" {
                index += 1
                guard index < args.count else { throw ConversionCommandError.missingLanguage }
                languages.append(try language(args[index]))
            } else if argument.hasPrefix("--lang=") {
                languages.append(try language(String(argument.dropFirst("--lang=".count))))
            } else if argument == "--jobs" {
                index += 1
                guard index < args.count else { throw ConversionCommandError.missingJobs }
                jobs = try jobCount(args[index])
            } else if argument.hasPrefix("--jobs=") {
                jobs = try jobCount(String(argument.dropFirst("--jobs=".count)))
            } else if argument == "--parallel-cues" {
                index += 1
                guard index < args.count else { throw ConversionCommandError.missingParallelCues }
                parallelCues = try parallelCuesValue(args[index])
            } else if argument.hasPrefix("--parallel-cues=") {
                parallelCues = try parallelCuesValue(String(argument.dropFirst("--parallel-cues=".count)))
            } else if argument == "--parallel-files" {
                index += 1
                guard index < args.count else { throw ConversionCommandError.missingParallelFiles }
                parallelFiles = try parallelFilesValue(args[index])
            } else if argument.hasPrefix("--parallel-files=") {
                parallelFiles = try parallelFilesValue(String(argument.dropFirst("--parallel-files=".count)))
            } else if argument.hasPrefix("-") {
                throw ConversionCommandError.unknownOption(argument)
            } else {
                positionals.append(argument)
            }
            index += 1
        }
        guard let input = positionals.first else { throw ConversionCommandError.missingInput }
        if languages.isEmpty { languages = ["en-US"] }
        let inputs: [ConversionCommandInput]
        let outputPath: String
        if parallelFiles != nil {
            inputs = positionals.map { path in
                ConversionCommandInput(inputPath: path, outputPath: defaultOutputPath(for: path))
            }
            outputPath = inputs[0].outputPath
        } else if positionals.count > 2 {
            throw ConversionCommandError.unexpectedArgument(positionals[2])
        } else {
            outputPath = positionals.count == 2 ? positionals[1] : defaultOutputPath(for: input)
            inputs = [ConversionCommandInput(inputPath: input, outputPath: outputPath)]
        }
        return .convert(
            ConversionCommand(
                inputPath: input,
                outputPath: outputPath,
                languages: languages,
                jobs: jobs,
                italics: italics,
                retryIfNoText: retryIfNoText,
                compute: compute,
                handoff: handoff,
                benchmark: benchmark,
                parallelCues: parallelCues,
                parallelFiles: parallelFiles,
                inputs: inputs
            )
        )
    }

    /// `movie.sup` and `movie.mkv` become `movie.srt` in the same directory.
    /// The path is not looked up on disk, and a relative path stays relative.
    public static func defaultOutputPath(for inputPath: String) -> String {
        let path = inputPath as NSString
        let ext = path.pathExtension.lowercased()
        if ext == "sup" || ext == "mkv" {
            let base = path.deletingPathExtension as NSString
            return base.appendingPathExtension("srt") ?? (path.deletingPathExtension + ".srt")
        }
        return path.appendingPathExtension("srt") ?? (inputPath + ".srt")
    }

    private func parallelChoice(_ degree: ParallelDegree?) -> (mode: ParallelScalingMode, count: Int) {
        switch degree {
        case nil, .auto:
            return (.auto, jobs)
        case let .count(value):
            return (.manual, value)
        }
    }

    private static func language(_ value: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw ConversionCommandError.missingLanguage }
        return trimmed
    }

    private static func jobCount(_ value: String) throws -> Int {
        guard let number = Int(value), number >= 1 else {
            throw ConversionCommandError.invalidJobs(value)
        }
        return number
    }

    private static func parallelCuesValue(_ value: String) throws -> ParallelDegree {
        if value == "auto" { return .auto }
        guard let number = Int(value), (1...32).contains(number) else {
            throw ConversionCommandError.invalidParallelCues(value)
        }
        return .count(number)
    }

    private static func parallelFilesValue(_ value: String) throws -> ParallelDegree {
        if value == "auto" { return .auto }
        guard let number = Int(value), (1...4).contains(number) else {
            throw ConversionCommandError.invalidParallelFiles(value)
        }
        return .count(number)
    }

    private static func computeRoute(_ value: String) throws -> OCRComputeRoute {
        guard let route = OCRComputeRoute(rawValue: value) else {
            throw ConversionCommandError.invalidCompute(value)
        }
        return route
    }

    private static func handoffKind(_ value: String) throws -> OCRHandoff {
        guard let handoff = OCRHandoff(rawValue: value) else {
            throw ConversionCommandError.invalidHandoff(value)
        }
        return handoff
    }
}

public enum ConversionCommandError: Error, Equatable, CustomStringConvertible, LocalizedError {
    case missingInput
    case missingLanguage
    case missingJobs
    case invalidJobs(String)
    case unexpectedArgument(String)
    case unknownOption(String)
    case missingCompute
    case invalidCompute(String)
    case missingHandoff
    case invalidHandoff(String)
    case missingParallelCues
    case invalidParallelCues(String)
    case missingParallelFiles
    case invalidParallelFiles(String)

    public var description: String {
        switch self {
        case .missingInput:
            return "Give the path to a .sup file."
        case .missingLanguage:
            return "Add a language after --lang, such as en-US."
        case .missingJobs:
            return "Add a number after --jobs."
        case let .invalidJobs(value):
            return "Jobs must be a whole number of 1 or more, not \"\(value)\"."
        case let .unexpectedArgument(value):
            return "Unexpected extra argument \"\(value)\". Usage: pgs2srt <input.sup> [output.srt]"
        case let .unknownOption(value):
            return "Unknown option \"\(value)\"."
        case .missingCompute:
            return "Add a route after --compute: automatic, metal-main, or metal-all."
        case let .invalidCompute(value):
            return "Compute must be automatic, metal-main, or metal-all, not \"\(value)\"."
        case .missingHandoff:
            return "Add a handoff after --handoff: cgimage or ciimage."
        case let .invalidHandoff(value):
            return "Handoff must be cgimage or ciimage, not \"\(value)\"."
        case .missingParallelCues:
            return "Add auto or a number after --parallel-cues."
        case let .invalidParallelCues(value):
            return "Parallel cues must be auto or a whole number from 1 to 32, not \"\(value)\"."
        case .missingParallelFiles:
            return "Add auto or a number after --parallel-files."
        case let .invalidParallelFiles(value):
            return "Parallel files must be auto or a whole number from 1 to 4, not \"\(value)\"."
        }
    }

    public var errorDescription: String? { description }
}
