import Foundation

/// Arguments for the `pgs2srt` command. Parsing lives here so it can be tested
/// without a Mac. The command itself calls Apple Vision and only converts on macOS.
public struct ConversionCommand: Equatable, Sendable {
    public var inputPath: String
    public var outputPath: String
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

    /// Pictures read at once. `--benchmark` forces 1 and does not change `jobs`.
    public var runLimit: Int {
        benchmark ? 1 : jobs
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
        benchmark: Bool = false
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

    The .srt file is written next to the .sup file when you leave out output.srt.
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
      --handoff <kind>
                     cgimage (default) or ciimage. ciimage needs Metal.
                     Without Metal, the picture is handed off as a CGImage.
      --benchmark    Read one picture at a time and print timings.
                     The first two cues are left out of the summary.
                     --jobs is stored but does not raise that limit.
      -h, --help     Show this help
    """

    /// `arguments` is the full command line, including the program name at index 0.
    public static func parse(_ arguments: [String]) throws -> ParseOutcome {
        let args = Array(arguments.dropFirst())
        if args.contains(where: { $0 == "-h" || $0 == "--help" }) {
            return .help
        }
        var input: String?
        var output: String?
        var languages: [String] = []
        var jobs = 4
        var italics = false
        var retryIfNoText = true
        var compute = OCRComputeRoute.automatic
        var handoff = OCRHandoff.cgimage
        var benchmark = false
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
            } else if argument.hasPrefix("-") {
                throw ConversionCommandError.unknownOption(argument)
            } else if input == nil {
                input = argument
            } else if output == nil {
                output = argument
            } else {
                throw ConversionCommandError.unexpectedArgument(argument)
            }
            index += 1
        }
        guard let input else { throw ConversionCommandError.missingInput }
        if languages.isEmpty { languages = ["en-US"] }
        let outputPath = output ?? defaultOutputPath(for: input)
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
                benchmark: benchmark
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
        }
    }

    public var errorDescription: String? { description }
}
