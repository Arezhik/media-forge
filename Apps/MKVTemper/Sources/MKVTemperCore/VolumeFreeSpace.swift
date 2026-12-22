import Foundation

public enum FreeSpaceDecision: Equatable {
    case proceed
    case warnProceed
    case blockShortfall(requiredBytes: Int64, availableBytes: Int64)
}

public enum VolumeFreeSpace {
    /// Prefers the larger of `important` and `available`. Falls back to `statfs` when both are missing.
    public static func choose(important: Int64?, available: Int64?, statfs: Int64?) -> Int64? {
        let measured = [important, available].compactMap { $0 }
        if let best = measured.max() {
            return best
        }
        return statfs
    }

    /// Nil space is a warning, not a block. A volume smaller than `requiredBytes` is a shortfall.
    public static func evaluate(requiredBytes: Int64, availableBytes: Int64?) -> FreeSpaceDecision {
        guard let availableBytes else {
            return .warnProceed
        }
        if availableBytes < requiredBytes {
            return .blockShortfall(requiredBytes: requiredBytes, availableBytes: availableBytes)
        }
        return .proceed
    }
}
