import Foundation

// How many files Extract runs at once (issue #12). One at a Time is the 0.7.0
// behavior. Parallel fills a small number of slots. The picker is disabled
// during a run; the app stores the choice and reads it back here.
// Settings stores the Parallel concurrency (2...8) and whether a single track
// keeps its language code (issue #29).

/// One at a Time or Parallel. Persisted as the raw value.
public enum ExtractionMode: String, Sendable, CaseIterable, Codable {
    case oneAtATime
    case parallel

    public static let defaultsKey = "extractionMode"

    public var title: String {
        switch self {
        case .oneAtATime: return "One at a Time"
        case .parallel: return "Parallel"
        }
    }

    /// Jobs started together. One at a Time is always 1.
    /// Parallel uses `concurrency` when Settings has stored one (clamped to 2...8).
    /// Without one, it uses `ParallelLimit.default`.
    public func slotCount(activeProcessorCount: Int, concurrency: Int? = nil) -> Int {
        switch self {
        case .oneAtATime:
            return 1
        case .parallel:
            if let concurrency {
                return ParallelConcurrency.clamped(concurrency)
            }
            return ParallelLimit.default(activeProcessorCount: activeProcessorCount)
        }
    }

    public static func load(_ defaults: UserDefaults = .standard) -> ExtractionMode {
        guard let raw = defaults.string(forKey: defaultsKey), let mode = ExtractionMode(rawValue: raw) else {
            return .oneAtATime
        }
        return mode
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }
}

/// How many files Parallel runs at once before Settings stores a choice.
public enum ParallelLimit {
    /// `max(2, min(activeProcessorCount / 2, 4))`. The floor of 2 is intentional:
    /// a 2-core Mac would otherwise make Parallel the same as One at a Time.
    public static func `default`(activeProcessorCount: Int) -> Int {
        let cores = max(0, activeProcessorCount)
        return max(2, min(cores / 2, 4))
    }
}

/// Parallel concurrency from Settings. The stepper is 2...8.
/// A missing value stays on `ParallelLimit.default`, which is already at least 2.
public enum ParallelConcurrency {
    public static let minimum = 2
    public static let maximum = 8
    public static let defaultsKey = "parallelConcurrency"

    public static func clamped(_ value: Int) -> Int {
        min(maximum, max(minimum, value))
    }

    /// Stored choice, or the processor default when the user has not set one.
    /// A stored value outside 2...8 is clamped, including a 0 or 1.
    public static func load(_ defaults: UserDefaults, activeProcessorCount: Int) -> Int {
        guard defaults.object(forKey: defaultsKey) != nil else {
            return ParallelLimit.default(activeProcessorCount: activeProcessorCount)
        }
        return clamped(defaults.integer(forKey: defaultsKey))
    }

    public static func save(_ value: Int, to defaults: UserDefaults) {
        defaults.set(clamped(value), forKey: defaultsKey)
    }

    /// How many of `pending` files may extract together.
    /// One at a Time admits 1. Parallel admits the clamped concurrency.
    public static func admitted(pending: Int, mode: ExtractionMode, concurrency: Int) -> Int {
        let slots = mode.slotCount(activeProcessorCount: 0, concurrency: concurrency)
        return min(max(0, pending), slots)
    }
}

/// "Always include language code". Off keeps `Movie.srt` for a single track.
public enum LanguageCodeNaming {
    public static let defaultsKey = "alwaysIncludeLanguageCode"

    /// Missing key is off, so existing files stay `Movie.srt`.
    public static func load(_ defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: defaultsKey)
    }

    public static func save(_ enabled: Bool, to defaults: UserDefaults) {
        defaults.set(enabled, forKey: defaultsKey)
    }
}

/// The concurrency and language-code phrases in the debug-log header.
public enum ExtractionSettingsLine {
    public static func fragment(concurrency: Int, alwaysIncludeLanguageCode: Bool) -> String {
        let count = ParallelConcurrency.clamped(concurrency)
        let language = alwaysIncludeLanguageCode ? "on" : "off"
        return "concurrency \(count), always include language code \(language)"
    }
}
