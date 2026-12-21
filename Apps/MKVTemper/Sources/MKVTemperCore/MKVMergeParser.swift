import Foundation

public struct MKVMergeTrack: Equatable {
    public let id: Int
    public let type: String
    public let codec: String
    public let codecID: String?
    public let language: String?

    public init(id: Int, type: String, codec: String, codecID: String?, language: String?) {
        self.id = id
        self.type = type
        self.codec = codec
        self.codecID = codecID
        self.language = language
    }
}

public struct MKVMergeIdentifyResult: Equatable {
    public let fileName: String?
    public let containerType: String?
    public let recognized: Bool
    public let supported: Bool
    public let tracks: [MKVMergeTrack]

    public init(
        fileName: String?,
        containerType: String?,
        recognized: Bool,
        supported: Bool,
        tracks: [MKVMergeTrack]
    ) {
        self.fileName = fileName
        self.containerType = containerType
        self.recognized = recognized
        self.supported = supported
        self.tracks = tracks
    }
}

public struct MKVMergeRunResult: Equatable {
    public enum Status: String, Equatable {
        /// Exit code 0.
        case ok
        /// Exit code 1.
        case warnings
        /// Exit code 2, or any other non-zero code.
        case error
    }

    public let exitCode: Int32
    public let status: Status
    public let warningLines: [String]
    public let errorLines: [String]
    public let progress: Double?

    public init(
        exitCode: Int32,
        status: Status,
        warningLines: [String],
        errorLines: [String],
        progress: Double?
    ) {
        self.exitCode = exitCode
        self.status = status
        self.warningLines = warningLines
        self.errorLines = errorLines
        self.progress = progress
    }
}

public enum MKVMergeParser {
    public static func parseIdentifyJSON(_ json: String) -> MKVMergeIdentifyResult {
        guard let data = json.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else {
            return MKVMergeIdentifyResult(
                fileName: nil,
                containerType: nil,
                recognized: false,
                supported: false,
                tracks: []
            )
        }

        let container = root["container"] as? [String: Any]
        let tracksValue = root["tracks"] as? [Any] ?? []
        let tracks = tracksValue.compactMap { item -> MKVMergeTrack? in
            guard let track = item as? [String: Any] else {
                return nil
            }
            guard let id = intValue(track["id"]) else {
                return nil
            }
            let properties = track["properties"] as? [String: Any]
            return MKVMergeTrack(
                id: id,
                type: stringValue(track["type"]) ?? "",
                codec: stringValue(track["codec"]) ?? "",
                codecID: stringValue(properties?["codec_id"]),
                language: stringValue(properties?["language"])
            )
        }

        return MKVMergeIdentifyResult(
            fileName: stringValue(root["file_name"]),
            containerType: stringValue(container?["type"]),
            recognized: boolValue(container?["recognized"]),
            supported: boolValue(container?["supported"]),
            tracks: tracks
        )
    }

    /// Exit codes: 0 ok, 1 warnings, 2 error. Any other non-zero code is an error.
    public static func parseRunOutput(stdout: String, stderr: String, exitCode: Int32) -> MKVMergeRunResult {
        let combined = (stdout + "\n" + stderr)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var warnings: [String] = []
        var errors: [String] = []
        var progress: Double?

        for raw in combined.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty {
                continue
            }
            let lower = line.lowercased()
            if lower.hasPrefix("progress:") {
                if let percent = firstInteger(in: line) {
                    progress = min(max(Double(percent) / 100.0, 0), 1)
                }
            }
            if lower.contains("warning:") {
                warnings.append(line)
            }
            if lower.contains("error:") {
                errors.append(line)
            }
        }

        let status: MKVMergeRunResult.Status
        switch exitCode {
        case 0:
            status = .ok
        case 1:
            status = .warnings
        default:
            status = .error
        }

        return MKVMergeRunResult(
            exitCode: exitCode,
            status: status,
            warningLines: warnings,
            errorLines: errors,
            progress: progress
        )
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let text = value as? String {
            return text
        }
        if let number = value as? NSNumber {
            return number.stringValue
        }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int {
            return number
        }
        if let number = value as? NSNumber {
            return number.intValue
        }
        return nil
    }

    private static func boolValue(_ value: Any?) -> Bool {
        if let flag = value as? Bool {
            return flag
        }
        if let number = value as? NSNumber {
            return number.boolValue
        }
        return false
    }

    private static func firstInteger(in text: String) -> Int? {
        var digits = ""
        var started = false
        for character in text {
            if character.isNumber {
                digits.append(character)
                started = true
            } else if started {
                break
            }
        }
        return Int(digits)
    }
}
