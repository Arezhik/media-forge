/// Flags passed to `mkvalidator`. Defaults match Scan Mode: details on, everything else off.
public struct ValidatorOptions: Equatable {
    public let noWarn: Bool
    public let details: Bool
    public let live: Bool
    public let quick: Bool
    public let divx: Bool

    public init(
        noWarn: Bool = false,
        details: Bool = true,
        live: Bool = false,
        quick: Bool = false,
        divx: Bool = false
    ) {
        self.noWarn = noWarn
        self.details = details
        self.live = live
        self.quick = quick
        self.divx = divx
    }

    public static var `default`: ValidatorOptions { ValidatorOptions() }
}

/// Builds the `mkvalidator` argument vector. The input path is always last.
public enum ValidatorArguments {
    public static func build(inputPath: String, options: ValidatorOptions = .default) -> [String] {
        var arguments: [String] = []
        appendFlags(of: options, to: &arguments)
        arguments.append(inputPath)
        return arguments
    }

    /// Enabled flags in argv order, without the input path, for the Scan Mode context strip.
    /// `--live` is the Live-Stream Profile flag.
    public static func summaryFlags(for options: ValidatorOptions) -> [String] {
        var flags: [String] = []
        appendFlags(of: options, to: &flags)
        return flags
    }

    private static func appendFlags(of options: ValidatorOptions, to arguments: inout [String]) {
        if options.noWarn {
            arguments.append("--no-warn")
        }
        if options.details {
            arguments.append("--details")
        }
        if options.live {
            arguments.append("--live")
        }
        if options.quick {
            arguments.append("--quick")
        }
        if options.divx {
            arguments.append("--divx")
        }
    }
}
