import Foundation
import MediaCore

/// Synthetic subtitle media for MP4SubRip. v1 writes `tx3g` (`.mp4`) and discrete
/// `c608` (`.mov`). `c708` is a usage error and is not generated.
public enum MP4SubGenFormat: String, Equatable, Sendable {
    case tx3g
    case c608
}

/// One caption. Every cue has at least two lines.
public struct MP4SubGenCue: Equatable, Sendable {
    public var lines: [String]

    public init(lines: [String]) {
        self.lines = lines
    }
}

/// A parsed `mp4subgen` request.
public struct MP4SubGenOptions: Equatable, Sendable {
    public static let defaultHoldSeconds = 2

    public var format: MP4SubGenFormat
    public var outputPath: String
    public var cues: [MP4SubGenCue]
    /// Whole seconds each cue stays on screen.
    public var holdSeconds: Int
    public var writeExpectedSRT: Bool

    public init(
        format: MP4SubGenFormat,
        outputPath: String,
        cues: [MP4SubGenCue],
        holdSeconds: Int = MP4SubGenOptions.defaultHoldSeconds,
        writeExpectedSRT: Bool = false
    ) {
        self.format = format
        self.outputPath = outputPath
        self.cues = cues
        self.holdSeconds = holdSeconds
        self.writeExpectedSRT = writeExpectedSRT
    }

    public func validate() throws {
        if outputPath.isEmpty {
            throw MP4SubGenError.usage("-o is required.")
        }
        if holdSeconds < 1 {
            throw MP4SubGenError.usage("--duration needs a whole number of seconds, at least 1.")
        }
        if cues.isEmpty {
            throw MP4SubGenError.usage("At least one cue is required.")
        }
        for cue in cues {
            if cue.lines.count < 2 {
                throw MP4SubGenError.usage("Each cue needs at least two lines.")
            }
            if cue.lines.contains(where: { $0.isEmpty }) {
                throw MP4SubGenError.usage("A cue line is empty.")
            }
        }
        let ext = (outputPath as NSString).pathExtension.lowercased()
        switch format {
        case .tx3g:
            if ext != "mp4" {
                throw MP4SubGenError.usage("tx3g output must use .mp4.")
            }
        case .c608:
            if ext != "mov" {
                throw MP4SubGenError.usage(
                    "c608 output must use .mov. Discrete c608 in an MP4 is not supported."
                )
            }
        }
    }
}

public enum MP4SubGenInvocation: Equatable, Sendable {
    case help
    case generate(MP4SubGenOptions)
}

public enum MP4SubGenError: Error, Equatable, CustomStringConvertible, LocalizedError, Sendable {
    case usage(String)
    case missingFFmpeg
    case couldNotStart
    case ffmpegFailed(status: Int32, message: String)
    case io(String)

    public var exitCode: Int32 {
        switch self {
        case .usage:
            return 2
        case .missingFFmpeg, .couldNotStart, .ffmpegFailed, .io:
            return 1
        }
    }

    public var errorDescription: String? { description }

    public var description: String {
        switch self {
        case let .usage(message), let .io(message):
            return message
        case .missingFFmpeg:
            return "ffmpeg not found. Install it with Homebrew, or put it on PATH."
        case .couldNotStart:
            return "ffmpeg could not be started."
        case let .ffmpegFailed(status, message):
            let detail = MP4SubGenError.flatten(message)
            if detail.isEmpty {
                return "ffmpeg stopped with exit code \(status)."
            }
            return "ffmpeg stopped with exit code \(status): \(detail)"
        }
    }

    private static func flatten(_ message: String) -> String {
        let flat = message.split(whereSeparator: \.isNewline).joined(separator: " ")
        let trimmed = flat.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 500 { return trimmed }
        return String(trimmed.prefix(500)) + "…"
    }
}

/// Parses `mp4subgen` arguments. The executable and the tests share this.
public enum MP4SubGenCommand {
    public static let helpText = """
    Usage: mp4subgen <tx3g|c608> -o PATH [--text TEXT] [--duration N] [--srt]

    Writes a short synthetic video with a subtitle track. Needs ffmpeg.
      tx3g                 mov_text in an .mp4 (codec tag tx3g).
      c608                 discrete EIA-608 in a .mov (codec tag c608).
      -o, --output PATH    Output media path. Required. The extension must match the type.
      --text TEXT          Cue text. \\n separates lines. A blank line separates cues.
                           Each cue needs at least two lines. Default is a built-in set of multi-line cues.
      --duration N         Whole seconds each cue stays on screen. Default 2. At least 1.
      --srt                Also write a matching .srt next to the media file.
      -h, --help           Show this help.

    c708 is not supported. Discrete c608 in an MP4 is not supported.
    """

    public static func parse(_ arguments: [String]) throws -> MP4SubGenInvocation {
        var formatRaw: String?
        var output: String?
        var text: String?
        var duration = MP4SubGenOptions.defaultHoldSeconds
        var writeSRT = false
        var sawHelp = false

        var index = 1
        while index < arguments.count {
            let flag = arguments[index]
            index += 1
            switch flag {
            case "-h", "--help":
                sawHelp = true
            case "--srt":
                writeSRT = true
            case "-o", "--output":
                output = try value(after: flag, arguments: arguments, index: &index)
            case "--text":
                text = try value(after: flag, arguments: arguments, index: &index)
            case "--duration":
                duration = try positiveInteger(
                    try value(after: flag, arguments: arguments, index: &index),
                    flag: flag
                )
            default:
                if flag.hasPrefix("-") {
                    throw MP4SubGenError.usage("Unknown flag \(flag).")
                }
                if formatRaw != nil {
                    throw MP4SubGenError.usage("Unexpected argument \(flag).")
                }
                formatRaw = flag
            }
        }
        if sawHelp {
            return .help
        }
        guard let formatRaw else {
            throw MP4SubGenError.usage("Type is required: tx3g or c608.")
        }
        if formatRaw.lowercased() == "c708" {
            throw MP4SubGenError.usage("c708 is not supported. mp4subgen writes tx3g or discrete c608.")
        }
        guard let format = MP4SubGenFormat(rawValue: formatRaw.lowercased()) else {
            throw MP4SubGenError.usage("Type must be tx3g or c608.")
        }
        guard let output else {
            throw MP4SubGenError.usage("-o is required.")
        }
        let cues: [MP4SubGenCue]
        if let text {
            cues = try MP4SubGenText.cues(from: text)
        } else {
            cues = MP4SubGenText.builtin
        }
        let options = MP4SubGenOptions(
            format: format,
            outputPath: output,
            cues: cues,
            holdSeconds: duration,
            writeExpectedSRT: writeSRT
        )
        try options.validate()
        return .generate(options)
    }

    private static func value(after flag: String, arguments: [String], index: inout Int) throws -> String {
        guard index < arguments.count else {
            throw MP4SubGenError.usage("\(flag) needs a value.")
        }
        let raw = arguments[index]
        index += 1
        return raw
    }

    private static func positiveInteger(_ raw: String, flag: String) throws -> Int {
        if raw.isEmpty || raw.contains(where: { !$0.isNumber }) {
            throw MP4SubGenError.usage("\(flag) needs a whole number of seconds, at least 1.")
        }
        guard let value = Int(raw), value >= 1 else {
            throw MP4SubGenError.usage("\(flag) needs a whole number of seconds, at least 1.")
        }
        return value
    }
}

enum MP4SubGenText {
    /// Several cues, each with two lines, in the same spirit as pgsgen's built-in list.
    static let builtin: [MP4SubGenCue] = [
        MP4SubGenCue(lines: ["I told you.", "Do not open it."]),
        MP4SubGenCue(lines: ["Meet me downstairs.", "Bring the blue folder."]),
        MP4SubGenCue(lines: ["The gate is locked.", "We will use the side door."]),
        MP4SubGenCue(lines: ["Stay with the others.", "I will find another way."])
    ]

    /// `\n` in the argument (backslash plus n, or a real newline) splits lines.
    /// A blank line ends a cue.
    static func cues(from raw: String) throws -> [MP4SubGenCue] {
        var text = unescape(raw)
        text = text.replacingOccurrences(of: "\r\n", with: "\n")
        text = text.replacingOccurrences(of: "\r", with: "\n")
        if text.hasSuffix("\n") {
            text.removeLast()
        }
        if text.isEmpty {
            throw MP4SubGenError.usage("--text has no cues.")
        }
        let rows = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var cues: [MP4SubGenCue] = []
        var buffer: [String] = []

        func flush() throws {
            if buffer.isEmpty { return }
            if buffer.count < 2 {
                throw MP4SubGenError.usage("Each cue needs at least two lines.")
            }
            cues.append(MP4SubGenCue(lines: buffer))
            buffer = []
        }

        for row in rows {
            if row.trimmingCharacters(in: .whitespaces).isEmpty {
                try flush()
                continue
            }
            buffer.append(row.trimmingCharacters(in: .whitespaces))
        }
        try flush()
        if cues.isEmpty {
            throw MP4SubGenError.usage("--text has no cues.")
        }
        return cues
    }

    /// Turns the two-character sequence backslash-n into a newline. Real newlines stay.
    static func unescape(_ raw: String) -> String {
        var result = ""
        result.reserveCapacity(raw.count)
        var index = raw.startIndex
        while index < raw.endIndex {
            if raw[index] == "\\" {
                let next = raw.index(after: index)
                if next < raw.endIndex, raw[next] == "n" {
                    result.append("\n")
                    index = raw.index(after: next)
                    continue
                }
            }
            result.append(raw[index])
            index = raw.index(after: index)
        }
        return result
    }
}

enum MP4SubGenSRT {
    static func render(cues: [MP4SubGenCue], holdSeconds: Int) -> String {
        let rendered = cues.enumerated().map { index, cue in
            let start = index * holdSeconds * 1000
            let end = start + holdSeconds * 1000
            return SubtitleCue(
                startMilliseconds: start,
                endMilliseconds: end,
                text: cue.lines.joined(separator: "\n")
            )
        }
        return SRTDocument.render(rendered)
    }
}

/// One ffmpeg launch. Tests pass a stand-in. `live` searches PATH and the usual folders.
public enum MP4SubGen {
    public struct RunResult: Equatable, Sendable {
        public var status: Int32
        public var standardError: String

        public init(status: Int32, standardError: String) {
            self.status = status
            self.standardError = standardError
        }
    }

    public struct Runner: Sendable {
        public var locate: @Sendable () -> String?
        public var run: @Sendable (String, [String]) throws -> RunResult

        public init(
            locate: @escaping @Sendable () -> String?,
            run: @escaping @Sendable (String, [String]) throws -> RunResult
        ) {
            self.locate = locate
            self.run = run
        }

        public static let live = Runner(
            locate: {
                ExternalTool.locate(.primary, customPath: nil)?["ffmpeg"]
            },
            run: { executable, arguments in
                try MP4SubGenLaunch.run(executable: executable, arguments: arguments)
            }
        )
    }

    /// `<output-basename>.srt` beside the media file.
    public static func expectedSRTPath(for outputPath: String) -> String {
        URL(fileURLWithPath: outputPath)
            .deletingPathExtension()
            .appendingPathExtension("srt")
            .path
    }

    public static func write(_ options: MP4SubGenOptions, runner: Runner = .live) throws {
        try options.validate()
        guard let ffmpeg = runner.locate() else {
            throw MP4SubGenError.missingFFmpeg
        }
        let srt = MP4SubGenSRT.render(cues: options.cues, holdSeconds: options.holdSeconds)
        let scc: String?
        if options.format == .c608 {
            scc = try MP4SubGenSCC.document(cues: options.cues, holdSeconds: options.holdSeconds)
        } else {
            scc = nil
        }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("mp4subgen-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        } catch {
            throw MP4SubGenError.io("Could not create a temporary folder.")
        }
        defer { try? FileManager.default.removeItem(at: temp) }

        let seconds = options.cues.count * options.holdSeconds + 1
        let arguments: [String]
        switch options.format {
        case .tx3g:
            let input = temp.appendingPathComponent("captions.srt")
            try writeText(srt, to: input)
            arguments = ffmpegArguments(
                seconds: seconds,
                subtitleFormat: "srt",
                subtitlePath: input.path,
                subtitleCodec: "mov_text",
                outputPath: options.outputPath
            )
        case .c608:
            let input = temp.appendingPathComponent("captions.scc")
            try writeText(scc ?? "", to: input)
            arguments = ffmpegArguments(
                seconds: seconds,
                subtitleFormat: "scc",
                subtitlePath: input.path,
                subtitleCodec: "copy",
                outputPath: options.outputPath
            )
        }
        let result: RunResult
        do {
            result = try runner.run(ffmpeg, arguments)
        } catch let error as MP4SubGenError {
            throw error
        } catch {
            throw MP4SubGenError.couldNotStart
        }
        guard result.status == 0 else {
            try? FileManager.default.removeItem(atPath: options.outputPath)
            throw MP4SubGenError.ffmpegFailed(status: result.status, message: result.standardError)
        }
        if !FileManager.default.fileExists(atPath: options.outputPath) {
            throw MP4SubGenError.ffmpegFailed(
                status: result.status,
                message: "ffmpeg did not write \(options.outputPath)."
            )
        }
        if options.writeExpectedSRT {
            try writeText(srt, to: URL(fileURLWithPath: expectedSRTPath(for: options.outputPath)))
        }
    }

    private static func ffmpegArguments(
        seconds: Int,
        subtitleFormat: String,
        subtitlePath: String,
        subtitleCodec: String,
        outputPath: String
    ) -> [String] {
        [
            "-hide_banner", "-loglevel", "error", "-nostdin", "-y",
            "-f", "lavfi", "-i", "color=c=black:s=64x64:r=30:d=\(seconds)",
            "-f", subtitleFormat, "-i", subtitlePath,
            "-map", "0:v", "-map", "1:s",
            "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p",
            "-c:s", subtitleCodec,
            "-t", "\(seconds)",
            outputPath
        ]
    }

    private static func writeText(_ text: String, to url: URL) throws {
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw MP4SubGenError.io("Could not write \(url.path).")
        }
    }
}

/// Synchronous ffmpeg launch. stdout is discarded. The picture is a carrier, so
/// a full pipe is not needed, and reading stderr before `waitUntilExit` avoids a stall.
private enum MP4SubGenLaunch {
    static func run(executable: String, arguments: [String]) throws -> MP4SubGen.RunResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ToolEnvironment.forTools()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        do {
            try process.run()
        } catch {
            throw MP4SubGenError.couldNotStart
        }
        let data = (try? stderrPipe.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        return MP4SubGen.RunResult(status: process.terminationStatus, standardError: text)
    }
}
