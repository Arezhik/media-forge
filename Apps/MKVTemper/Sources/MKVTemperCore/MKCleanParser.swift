import Foundation

public struct MKCleanResult: Equatable {
    public let exitCode: Int32
    public let success: Bool
    public let skippedV2Elements: [String]
    public let errorLines: [String]
    /// Last `Progress a/b: N%` value, clamped to 0...1.
    public let progress: Double?

    public init(
        exitCode: Int32,
        success: Bool,
        skippedV2Elements: [String],
        errorLines: [String],
        progress: Double?
    ) {
        self.exitCode = exitCode
        self.success = success
        self.skippedV2Elements = skippedV2Elements
        self.errorLines = errorLines
        self.progress = progress
    }
}

public enum MKCleanParser {
    public static func parse(stdout: String, stderr: String, exitCode: Int32) -> MKCleanResult {
        let combined = (stdout + "\n" + stderr)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var skipped: [String] = []
        var errors: [String] = []
        var progress: Double?

        for raw in combined.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty {
                continue
            }
            if let name = skippedV2Element(in: line) {
                skipped.append(name)
                continue
            }
            if let value = progressValue(in: line) {
                progress = value
                continue
            }
            if isErrorLine(line) {
                errors.append(line)
            }
        }

        return MKCleanResult(
            exitCode: exitCode,
            success: exitCode == 0 && errors.isEmpty,
            skippedV2Elements: skipped,
            errorLines: errors,
            progress: progress
        )
    }

    /// `The Colour element at 12 is not part of profile 'matroska v2', skipping`
    private static func skippedV2Element(in line: String) -> String? {
        let lower = line.lowercased()
        guard lower.contains("not part of profile"), lower.contains("skipping"), lower.contains("v2") else {
            return nil
        }
        guard let the = line.range(of: "The "), let element = line.range(of: " element at") else {
            return nil
        }
        guard the.upperBound <= element.lowerBound else {
            return nil
        }
        let name = line[the.upperBound..<element.lowerBound].trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : String(name)
    }

    private static func progressValue(in line: String) -> Double? {
        guard line.hasPrefix("Progress ") else {
            return nil
        }
        guard let colon = line.lastIndex(of: ":") else {
            return nil
        }
        let tail = line[line.index(after: colon)...]
        let digits = tail.prefix(while: { $0 == " " || $0.isNumber }).filter { $0.isNumber }
        guard let percent = Int(digits) else {
            return nil
        }
        return min(max(Double(percent) / 100.0, 0), 1)
    }

    private static func isErrorLine(_ line: String) -> Bool {
        let lower = line.lowercased()
        if lower.contains("skipping") || lower.hasPrefix("progress ") {
            return false
        }
        if lower.contains("error") || lower.contains("failed") || lower.hasPrefix("could not") {
            return true
        }
        return false
    }
}
