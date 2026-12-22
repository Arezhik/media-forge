import Foundation

public enum FixRowStatus: String, Codable, Equatable {
    case ready
    case stale
    case missing
    case repairing
    case revalidating
    case repaired
    case unresolved
    case cancelled
    case failed

    public var displayTitle: String {
        switch self {
        case .ready:
            return "Ready"
        case .stale:
            return "Stale"
        case .missing:
            return "Missing"
        case .repairing:
            return "Repairing"
        case .revalidating:
            return "Revalidating"
        case .repaired:
            return "Repaired"
        case .unresolved:
            return "Unresolved"
        case .cancelled:
            return "Cancelled"
        case .failed:
            return "Failed"
        }
    }

    /// Missing and stale rows cannot be selected for a fix. Every other status can.
    public var isSelectableForFix: Bool {
        switch self {
        case .missing, .stale:
            return false
        case .ready, .repairing, .revalidating, .repaired, .unresolved, .cancelled, .failed:
            return true
        }
    }

    public func verificationText(
        step: Int = 1,
        total: Int = 1,
        percent: Int = 0,
        firstErrorCode: String? = nil,
        failureReason: String? = nil
    ) -> String {
        switch self {
        case .repaired:
            return "0 ERR · Web-Opt"
        case .repairing, .revalidating:
            return "Step \(step)/\(total) · \(percent)%"
        case .unresolved:
            if let firstErrorCode, !firstErrorCode.isEmpty {
                return "\(firstErrorCode) Persist"
            }
            return "Unresolved"
        case .stale:
            return "Modified on disk"
        case .missing:
            return "Not on disk"
        case .ready:
            return "Pending"
        case .cancelled:
            return "Cancelled"
        case .failed:
            return failureReason ?? "Failed"
        }
    }
}
