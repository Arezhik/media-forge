import Foundation

/// Where a synthetic subtitle sits on the 1920×1080 plane.
public enum PGSGenPosition: String, Equatable, Sendable {
    case bottom
    case top
}

/// One prewritten subtitle. A cue has one line, or two lines with no blank between them.
public struct PGSGenCueText: Equatable, Sendable {
    public var lines: [String]

    public init(lines: [String]) {
        self.lines = lines
    }

    public init(_ line: String) {
        self.lines = [line]
    }

    public init(_ first: String, _ second: String) {
        self.lines = [first, second]
    }

    /// SRT body for this cue. Lines stay in order and are separated by a newline.
    public var srtBody: String {
        lines.joined(separator: "\n")
    }
}

/// Flags for one `pgsgen` run. Defaults match the command-line tool.
public struct PGSGenOptions: Equatable, Sendable {
    public static let defaultMargin = 55
    public static let defaultHold = 48
    public static let defaultGap = 24
    public static let minimumHold = 24
    public static let planeWidth = 1920
    public static let planeHeight = 1080
    public static let maxLineWidth = 1_200
    public static let maxODSBytes = 65_535
    public static let topY = 66

    public var cues: Int
    public var outputPath: String
    public var margin: Int
    public var position: PGSGenPosition
    public var hold: Int
    public var gap: Int
    public var seed: UInt64
    /// `nil` selects the built-in line list.
    public var linesPath: String?

    public init(
        cues: Int,
        outputPath: String,
        margin: Int = PGSGenOptions.defaultMargin,
        position: PGSGenPosition = .bottom,
        hold: Int = PGSGenOptions.defaultHold,
        gap: Int = PGSGenOptions.defaultGap,
        seed: UInt64 = 0,
        linesPath: String? = nil
    ) {
        self.cues = cues
        self.outputPath = outputPath
        self.margin = margin
        self.position = position
        self.hold = hold
        self.gap = gap
        self.seed = seed
        self.linesPath = linesPath
    }

    /// Flag checks that do not need a destination path or a bitmap.
    public func validateForGeneration() throws {
        if cues < 1 {
            throw PGSGenError.usage("--cues must be at least 1.")
        }
        if hold < PGSGenOptions.minimumHold {
            throw PGSGenError.usage("--hold must be at least 24.")
        }
        if gap < 0 {
            throw PGSGenError.usage("--gap must be at least 0.")
        }
        if margin < 0 {
            throw PGSGenError.usage("--margin must be at least 0.")
        }
    }

    /// Usage checks that do not need to draw a bitmap.
    public func validate() throws {
        try validateForGeneration()
        if outputPath.isEmpty {
            throw PGSGenError.usage("--output is required.")
        }
    }
}

public enum PGSGenError: Error, Equatable, CustomStringConvertible, Sendable {
    /// Bad flags, bad script text, or another problem the caller can fix before generation.
    case usage(String)
    /// The pictures could not be built (too wide, off the plane, ODS too large).
    case generation(String)
    /// Reading or writing a file failed.
    case io(String)

    public var exitCode: Int32 {
        switch self {
        case .usage:
            return 2
        case .generation, .io:
            return 1
        }
    }

    public var description: String {
        switch self {
        case let .usage(message), let .generation(message), let .io(message):
            return message
        }
    }
}

/// SplitMix64 plus the Fisher-Yates shuffle `pgsgen --seed` uses.
/// Seed 0 does not shuffle. The same seed yields the same order on macOS and Linux.
public struct SplitMix64: Sendable {
    public private(set) var state: UInt64

    public init(seed: UInt64) {
        self.state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    public static func shuffled<T>(_ items: [T], seed: UInt64) -> [T] {
        if seed == 0 || items.count < 2 {
            return items
        }
        var generator = SplitMix64(seed: seed)
        var copy = items
        var index = copy.count - 1
        while index >= 1 {
            let choice = Int(generator.next() % UInt64(index + 1))
            copy.swapAt(index, choice)
            index -= 1
        }
        return copy
    }
}

/// The fixed script, file parsing, and cue selection.
public enum PGSGenScript {
    /// Ordinary subtitle sentences, a little lorem ipsum, and a few two-line cues.
    /// The wording is part of the byte-stable fixture. Change it only on purpose.
    static func validateBuiltin() throws {
        for (offset, cue) in builtin.enumerated() {
            if cue.lines.isEmpty || cue.lines.count > 2 {
                throw PGSGenError.usage("The built-in list has a cue that is not one or two lines.")
            }
            for line in cue.lines {
                try validatePrintableASCII(line, lineNumber: offset + 1)
            }
        }
    }

    public static let builtin: [PGSGenCueText] = [
        PGSGenCueText("This is a test subtitle."),
        PGSGenCueText("The quick brown fox jumps."),
        PGSGenCueText("Hello, world."),
        PGSGenCueText("Please close the door."),
        PGSGenCueText("I will be right back."),
        PGSGenCueText("What time is it?"),
        PGSGenCueText("We should leave now."),
        PGSGenCueText("That was a close call."),
        PGSGenCueText("Do not forget the keys."),
        PGSGenCueText("She waited by the window."),
        PGSGenCueText("He never said a word."),
        PGSGenCueText("The train leaves at noon."),
        PGSGenCueText("Can you hear me now?"),
        PGSGenCueText("It is colder than yesterday."),
        PGSGenCueText("Turn left at the bridge."),
        PGSGenCueText("I already checked the lock."),
        PGSGenCueText("They arrived before sunset."),
        PGSGenCueText("Keep your voice down."),
        PGSGenCueText("This room is too dark."),
        PGSGenCueText("We need more time."),
        PGSGenCueText("Nothing happened after that."),
        PGSGenCueText("Call me when you land."),
        PGSGenCueText("The map is on the table."),
        PGSGenCueText("I thought you knew."),
        PGSGenCueText("Wait here for a minute."),
        PGSGenCueText("That answer is not enough."),
        PGSGenCueText("Look behind the curtain."),
        PGSGenCueText("The signal is getting weak."),
        PGSGenCueText("Everyone stayed quiet."),
        PGSGenCueText("I left the note outside."),
        PGSGenCueText("Are you sure about this?"),
        PGSGenCueText("We can try again tomorrow."),
        PGSGenCueText("The lights went out at once."),
        PGSGenCueText("Hold on, I am coming."),
        PGSGenCueText("It does not belong here."),
        PGSGenCueText("Please read the last line."),
        PGSGenCueText("Lorem ipsum dolor sit amet."),
        PGSGenCueText("Consectetur adipiscing elit sed do."),
        PGSGenCueText("I told you.", "Do not open it."),
        PGSGenCueText("Meet me downstairs.", "Bring the blue folder."),
        PGSGenCueText("The gate is locked.", "We will use the side door."),
        PGSGenCueText("Stay with the others.", "I will find another way."),
        PGSGenCueText("Lorem ipsum dolor sit amet,", "consectetur adipiscing elit."),
        PGSGenCueText("He looked at the clock.", "There was still time."),
    ]

    /// `.sup` is replaced with `.srt`. Any other path gets `.srt` appended.
    public static func sidecarSRTPath(for outputPath: String) -> String {
        if outputPath.hasSuffix(".sup") {
            return String(outputPath.dropLast(4)) + ".srt"
        }
        return outputPath + ".srt"
    }

    public static func load(path: String) throws -> [PGSGenCueText] {
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: path))
        } catch {
            throw PGSGenError.io("Could not read lines file \(path): \(error.localizedDescription)")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw PGSGenError.usage("Line 1 contains a character that is not printable ASCII.")
        }
        return try parse(text)
    }

    /// Blank lines end a cue. Two non-empty lines with no blank between them are one two-line cue.
    public static func parse(_ text: String) throws -> [PGSGenCueText] {
        var normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        if normalized.hasSuffix("\n") {
            normalized.removeLast()
        }
        if normalized.isEmpty {
            throw PGSGenError.usage("The lines file has no cues.")
        }
        let rows = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var cues: [PGSGenCueText] = []
        var buffer: [String] = []
        var bufferStart = 1

        func flush() throws {
            if buffer.isEmpty {
                return
            }
            if buffer.count > 2 {
                throw PGSGenError.usage("Line \(bufferStart) starts a cue with more than two lines.")
            }
            cues.append(PGSGenCueText(lines: buffer))
            buffer = []
        }

        for (offset, row) in rows.enumerated() {
            let lineNumber = offset + 1
            if row.isEmpty {
                try flush()
                continue
            }
            try validatePrintableASCII(row, lineNumber: lineNumber)
            if buffer.isEmpty {
                bufferStart = lineNumber
            }
            buffer.append(row)
            if buffer.count > 2 {
                throw PGSGenError.usage("Line \(bufferStart) starts a cue with more than two lines.")
            }
        }
        try flush()
        if cues.isEmpty {
            throw PGSGenError.usage("The lines file has no cues.")
        }
        return cues
    }

    public static func validatePrintableASCII(_ line: String, lineNumber: Int) throws {
        for scalar in line.unicodeScalars {
            let value = scalar.value
            if value < 0x20 || value > 0x7E {
                throw PGSGenError.usage(
                    "Line \(lineNumber) contains a character that is not printable ASCII."
                )
            }
        }
    }

    /// Cue `index` uses entry `index mod count` after the seed shuffle. Seed 0 keeps list order.
    public static func cues(count: Int, from script: [PGSGenCueText], seed: UInt64) throws -> [PGSGenCueText] {
        if count < 1 {
            throw PGSGenError.usage("--cues must be at least 1.")
        }
        if script.isEmpty {
            throw PGSGenError.usage("The lines file has no cues.")
        }
        let ordered = SplitMix64.shuffled(script, seed: seed)
        var selected: [PGSGenCueText] = []
        selected.reserveCapacity(count)
        for index in 0..<count {
            selected.append(ordered[index % ordered.count])
        }
        return selected
    }
}
