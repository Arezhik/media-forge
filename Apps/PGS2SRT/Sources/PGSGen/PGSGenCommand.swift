import Foundation

/// What `pgsgen` was asked to do.
public enum PGSGenInvocation: Equatable, Sendable {
    case help
    case generate(PGSGenOptions)
}

/// Parses `pgsgen` arguments. The executable and the tests share this.
public enum PGSGenCommand {
    public static let helpText = """
    Usage: pgsgen --cues N --output PATH [--margin PIXELS] [--position bottom|top] [--hold FRAMES] [--gap FRAMES] [--seed N] [--lines PATH]

    Writes a synthetic Blu-ray PGS .sup file and a matching .srt beside it.
      --cues N             How many subtitles to write. Required. At least 1.
      --output PATH        .sup path. Required. The .srt uses the same name.
      --margin PIXELS      Gap under the bitmap. Default 55.
      --position bottom|top  bottom grows up from the margin. top starts at y = 66.
      --hold FRAMES        How long each cue stays up, at 23.976 fps. Default 48. At least 24.
      --gap FRAMES         Blank frames between a clear and the next cue. Default 24.
      --seed N             Shuffle the line list. 0 keeps the list order.
      --lines PATH         Text file of cue lines. A blank line ends a cue.
    """

    public static func parse(_ arguments: [String]) throws -> PGSGenInvocation {
        var cues: Int?
        var output: String?
        var margin = PGSGenOptions.defaultMargin
        var position = PGSGenPosition.bottom
        var hold = PGSGenOptions.defaultHold
        var gap = PGSGenOptions.defaultGap
        var seed: UInt64 = 0
        var linesPath: String?
        var sawHelp = false

        var index = 1
        while index < arguments.count {
            let flag = arguments[index]
            index += 1
            switch flag {
            case "-h", "--help":
                sawHelp = true
            case "--cues":
                cues = try integer(try value(after: flag, arguments: arguments, index: &index), flag: flag)
            case "--output":
                output = try value(after: flag, arguments: arguments, index: &index)
            case "--margin":
                margin = try integer(try value(after: flag, arguments: arguments, index: &index), flag: flag)
            case "--position":
                let raw = try value(after: flag, arguments: arguments, index: &index)
                guard let parsed = PGSGenPosition(rawValue: raw) else {
                    throw PGSGenError.usage("--position must be bottom or top.")
                }
                position = parsed
            case "--hold":
                hold = try integer(try value(after: flag, arguments: arguments, index: &index), flag: flag)
            case "--gap":
                gap = try integer(try value(after: flag, arguments: arguments, index: &index), flag: flag)
            case "--seed":
                seed = try unsigned(try value(after: flag, arguments: arguments, index: &index), flag: flag)
            case "--lines":
                linesPath = try value(after: flag, arguments: arguments, index: &index)
            default:
                throw PGSGenError.usage("Unknown flag \(flag).")
            }
        }
        if sawHelp {
            return .help
        }
        guard let cues else {
            throw PGSGenError.usage("--cues is required.")
        }
        guard let output else {
            throw PGSGenError.usage("--output is required.")
        }
        let options = PGSGenOptions(
            cues: cues,
            outputPath: output,
            margin: margin,
            position: position,
            hold: hold,
            gap: gap,
            seed: seed,
            linesPath: linesPath
        )
        try options.validate()
        return .generate(options)
    }

    private static func value(after flag: String, arguments: [String], index: inout Int) throws -> String {
        guard index < arguments.count else {
            throw PGSGenError.usage("\(flag) needs a value.")
        }
        let raw = arguments[index]
        index += 1
        return raw
    }

    private static func integer(_ raw: String, flag: String) throws -> Int {
        if raw.isEmpty || raw == "-" || raw.contains(where: { !$0.isNumber && $0 != "-" }) || raw.dropFirst().contains("-") {
            throw PGSGenError.usage("\(flag) needs an integer value.")
        }
        guard let value = Int(raw) else {
            throw PGSGenError.usage("\(flag) needs an integer value.")
        }
        return value
    }

    private static func unsigned(_ raw: String, flag: String) throws -> UInt64 {
        if raw.isEmpty || raw.contains(where: { !$0.isNumber }) {
            throw PGSGenError.usage("\(flag) needs an integer value from 0 up.")
        }
        guard let value = UInt64(raw) else {
            throw PGSGenError.usage("\(flag) needs an integer value from 0 up.")
        }
        return value
    }
}
