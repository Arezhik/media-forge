/// Status stored on schema v1 `ScanManifestEntry.status`.
/// The manifest field stays a string; this enum is the closed set Scan Mode writes.
public enum ScanStatus: String, Equatable {
    case valid
    case warnings
    case errors
    case failed
}

/// Scan Mode result badge.
///
/// Classification uses parsed error and warning counts plus the process exit code.
/// It does not read `MKValidatorResult.appearsValid`: mkvalidator prints
/// "the file appears to be valid" even when ERR lines are present.
public enum ScanBadge: String, Equatable {
    case valid
    case warnings
    case errors
    case failed

    public static func classify(result: MKValidatorResult, exitCode: Int32) -> ScanBadge {
        if result.couldNotOpen || exitCode == -2 || result.exitCode == -2 {
            return .failed
        }
        if result.errorCount > 0 {
            return .errors
        }
        if result.warningCount > 0 {
            return .warnings
        }
        return .valid
    }

    public var displayLabel: String {
        switch self {
        case .valid:
            return "Valid"
        case .warnings:
            return "Warnings"
        case .errors:
            return "Errors"
        case .failed:
            return "Failed"
        }
    }

    public var scanStatus: ScanStatus {
        switch self {
        case .valid:
            return .valid
        case .warnings:
            return .warnings
        case .errors:
            return .errors
        case .failed:
            return .failed
        }
    }

    public var manifestStatus: String {
        scanStatus.rawValue
    }

    public init(scanStatus: ScanStatus) {
        switch scanStatus {
        case .valid:
            self = .valid
        case .warnings:
            self = .warnings
        case .errors:
            self = .errors
        case .failed:
            self = .failed
        }
    }

    public init?(manifestStatus: String) {
        guard let status = ScanStatus(rawValue: manifestStatus) else {
            return nil
        }
        self.init(scanStatus: status)
    }
}
