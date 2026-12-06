import Foundation

/// Where the Cues element sits, or why the file cannot be optimized.
public enum CuesStatus: Equatable, Sendable {
    case front
    case end
    case missing
    case corrupt(CuesCorruptReason)
    case unreadable(CuesUnreadableReason)

    /// Everything except Front. Unreadable is flagged and is not optimizable.
    public var isFlagged: Bool {
        if case .front = self { return false }
        return true
    }

    /// End, Missing, and Corrupt. Phase 2 may rewrite these. Front and Unreadable are not.
    public var isOptimizable: Bool {
        switch self {
        case .end, .missing, .corrupt:
            return true
        case .front, .unreadable:
            return false
        }
    }

    /// Optimizable rows start checked. Front and Unreadable start unchecked.
    public var startsChecked: Bool { isOptimizable }

    /// Severity order for the Cues column: Unreadable, Corrupt, Missing, End, Front.
    public var severityRank: Int {
        switch self {
        case .unreadable: return 0
        case .corrupt: return 1
        case .missing: return 2
        case .end: return 3
        case .front: return 4
        }
    }

    public var word: String {
        switch self {
        case .front: return "Front"
        case .end: return "End"
        case .missing: return "Missing"
        case .corrupt: return "Corrupt"
        case .unreadable: return "Unreadable"
        }
    }

    /// Exact corrupt / unreadable phrase stored with the status.
    public var reasonText: String? {
        switch self {
        case let .corrupt(reason):
            return reason.text
        case let .unreadable(reason):
            return reason.text
        case .front, .end, .missing:
            return nil
        }
    }
}

/// Why Cues cannot be used. The text is the phrase the issue requires.
public enum CuesCorruptReason: Equatable, Sendable {
    case dontParse
    case cueDoesNotPointToCluster
    case cueTimesNotInOrder
    case noVideoTrackCues

    public var text: String {
        switch self {
        case .dontParse:
            return "don't parse"
        case .cueDoesNotPointToCluster:
            return "a cue doesn't point to a Cluster"
        case .cueTimesNotInOrder:
            return "cue times aren't in order"
        case .noVideoTrackCues:
            return "there are no video-track cues"
        }
    }

    /// Contract §5 tooltip fragment. "don't parse" is spoken as "they don't parse".
    public var tooltipFragment: String {
        switch self {
        case .dontParse:
            return "they don't parse"
        default:
            return text
        }
    }
}

/// Why the file could not be read as EBML.
public enum CuesUnreadableReason: Equatable, Sendable {
    case notEBML
    case truncatedHeader
    case ioError
    case permissionDenied

    public var text: String {
        switch self {
        case .notEBML:
            return "not EBML"
        case .truncatedHeader:
            return "truncated header"
        case .ioError:
            return "I/O error"
        case .permissionDenied:
            return "permission denied"
        }
    }
}

/// Front when Cues sit before the first Cluster. End when they sit after it.
public enum CuesPlacement {
    public static func status(cuesOffset: Int64, firstClusterOffset: Int64) -> CuesStatus {
        if cuesOffset < firstClusterOffset { return .front }
        if cuesOffset > firstClusterOffset { return .end }
        return .corrupt(.dontParse)
    }
}
