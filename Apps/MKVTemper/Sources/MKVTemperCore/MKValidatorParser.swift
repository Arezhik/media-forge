import Foundation

public struct MKValidatorDiagnostic: Equatable {
    public let code: String
    public let message: String
    public let severity: DiagnosticSeverity

    public init(code: String, message: String, severity: DiagnosticSeverity) {
        self.code = code
        self.message = message
        self.severity = severity
    }
}

public struct MKValidatorTrack: Equatable {
    public let number: Int
    public let codecID: String
    public let bitsPerSecond: Int64

    public init(number: Int, codecID: String, bitsPerSecond: Int64) {
        self.number = number
        self.codecID = codecID
        self.bitsPerSecond = bitsPerSecond
    }
}

public struct MKValidatorResult: Equatable {
    public let exitCode: Int32
    public let diagnostics: [MKValidatorDiagnostic]
    public let tracks: [MKValidatorTrack]
    public let creator: String?
    public let filePath: String?
    public let appearsValid: Bool
    public let isWebOptimized: Bool
    public let cuesAtFront: Bool
    public let errorCount: Int
    public let warningCount: Int
    public let couldNotOpen: Bool

    public init(
        exitCode: Int32,
        diagnostics: [MKValidatorDiagnostic],
        tracks: [MKValidatorTrack],
        creator: String?,
        filePath: String?,
        appearsValid: Bool,
        isWebOptimized: Bool,
        cuesAtFront: Bool,
        errorCount: Int,
        warningCount: Int,
        couldNotOpen: Bool
    ) {
        self.exitCode = exitCode
        self.diagnostics = diagnostics
        self.tracks = tracks
        self.creator = creator
        self.filePath = filePath
        self.appearsValid = appearsValid
        self.isWebOptimized = isWebOptimized
        self.cuesAtFront = cuesAtFront
        self.errorCount = errorCount
        self.warningCount = warningCount
        self.couldNotOpen = couldNotOpen
    }
}

public enum MKValidatorParser {
    /// Parses mkvalidator text. Diagnostics are `ERR%03X:` / `WRN%03X:` lines on stderr.
    /// Carriage returns from the progress dots are stripped before the line scan.
    public static func parse(stdout: String, stderr: String, exitCode: Int32) -> MKValidatorResult {
        let combined = normalize(stdout + "\n" + stderr)
        var diagnostics: [MKValidatorDiagnostic] = []
        var tracks: [MKValidatorTrack] = []
        var creator: String?
        var filePath: String?
        var couldNotOpen = false
        var sawValidBanner = false
        var cuePositions: [Int64] = []
        var clusterPositions: [Int64] = []

        for line in combined.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                continue
            }
            if let diagnostic = diagnostic(from: trimmed) {
                diagnostics.append(diagnostic)
            } else if let track = track(from: trimmed) {
                tracks.append(track)
            }
            if creator == nil, let found = suffix(after: "created with ", in: trimmed) {
                creator = found
            }
            if filePath == nil, let found = quotedFilePath(in: trimmed) {
                filePath = found
            }
            if trimmed.contains("Could not open file") {
                couldNotOpen = true
            }
            if trimmed.contains("the file appears to be valid") {
                sawValidBanner = true
            }
            cuePositions.append(contentsOf: positions(on: trimmed, keyword: "Cues"))
            clusterPositions.append(contentsOf: positions(on: trimmed, keyword: "Cluster"))
        }

        let errorCount = diagnostics.filter { $0.severity == .error }.count
        let warningCount = diagnostics.filter { $0.severity == .warning }.count
        let layout = cuesLayout(
            text: combined,
            cuePositions: cuePositions,
            clusterPositions: clusterPositions
        )
        let appearsValid = sawValidBanner || (errorCount == 0 && exitCode == 0 && !couldNotOpen)

        return MKValidatorResult(
            exitCode: exitCode,
            diagnostics: diagnostics,
            tracks: tracks,
            creator: creator,
            filePath: filePath,
            appearsValid: appearsValid,
            isWebOptimized: layout.web,
            cuesAtFront: layout.cues,
            errorCount: errorCount,
            warningCount: warningCount,
            couldNotOpen: couldNotOpen
        )
    }

    private static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private static func diagnostic(from line: String) -> MKValidatorDiagnostic? {
        guard line.count >= 7 else {
            return nil
        }
        let code = String(line.prefix(6))
        guard isCode(code) else {
            return nil
        }
        let marker = line[line.index(line.startIndex, offsetBy: 6)]
        guard marker == ":" else {
            return nil
        }
        let message = line.dropFirst(7).trimmingCharacters(in: .whitespacesAndNewlines)
        let severity: DiagnosticSeverity = code.hasPrefix("ERR") ? .error : .warning
        return MKValidatorDiagnostic(code: code, message: String(message), severity: severity)
    }

    private static func isCode(_ token: String) -> Bool {
        guard token.count == 6 else {
            return false
        }
        let prefix = token.prefix(3)
        guard prefix == "ERR" || prefix == "WRN" else {
            return false
        }
        return token.suffix(3).allSatisfy { character in
            character.isHexDigit
        }
    }

    private static func track(from line: String) -> MKValidatorTrack? {
        guard line.hasPrefix("Track #"), line.contains("bits/s") else {
            return nil
        }
        let rest = line.dropFirst("Track #".count)
        let numberText = rest.prefix(while: { $0.isNumber })
        guard let number = Int(numberText), !numberText.isEmpty else {
            return nil
        }
        let tail = rest.dropFirst(numberText.count).trimmingCharacters(in: .whitespaces)
        let parts = tail.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 3, parts[parts.count - 1] == "bits/s" else {
            return nil
        }
        guard let bits = Int64(parts[parts.count - 2]) else {
            return nil
        }
        let codec = parts.dropLast(2).joined(separator: " ")
        guard !codec.isEmpty else {
            return nil
        }
        return MKValidatorTrack(number: number, codecID: codec, bitsPerSecond: bits)
    }

    private static func suffix(after prefix: String, in line: String) -> String? {
        guard let range = line.range(of: prefix) else {
            return nil
        }
        let value = line[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private static func quotedFilePath(in line: String) -> String? {
        guard let start = line.range(of: "file \"") else {
            return nil
        }
        let rest = line[start.upperBound...]
        guard let end = rest.lastIndex(of: "\"") else {
            return nil
        }
        let path = rest[..<end]
        return path.isEmpty ? nil : String(path)
    }

    private static func positions(on line: String, keyword: String) -> [Int64] {
        guard line.contains(keyword) else {
            return []
        }
        var found: [Int64] = []
        var search = line[...]
        while let range = search.range(of: keyword) {
            let after = search[range.upperBound...]
            if let at = after.range(of: " at ") {
                let digits = after[at.upperBound...].prefix(while: { $0.isNumber })
                if let value = Int64(digits), !digits.isEmpty {
                    found.append(value)
                }
            }
            search = search[range.upperBound...]
        }
        return found
    }

    private static func cuesLayout(
        text: String,
        cuePositions: [Int64],
        clusterPositions: [Int64]
    ) -> (web: Bool, cues: Bool) {
        let lower = text.lowercased()
        var web = lower.contains("web-optimized") || lower.contains("web optimized")
        var cues = lower.contains("cues-at-front")
            || lower.contains("cues at the front")
            || lower.contains("cues are at the front")
        if let cue = cuePositions.min(), let cluster = clusterPositions.min(), cue < cluster {
            cues = true
            web = true
        }
        if web {
            cues = true
        }
        return (web, cues)
    }
}

private extension Character {
    var isHexDigit: Bool {
        ("0"..."9").contains(self) || ("A"..."F").contains(self) || ("a"..."f").contains(self)
    }
}
