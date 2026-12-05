import Foundation

/// Where a converted `.srt` file is written.
public enum OutputPlacement: Equatable, Sendable {
    /// `Movie.sup` becomes `Movie.srt` in the same folder.
    case nextToSource
    /// Every file in the batch is written into this folder, using the source file's name.
    case folder(String)
}

/// When a finished batch may post a notification.
public enum BatchNotificationPolicy: String, Equatable, Sendable {
    /// The default. A finished batch notifies unless PGS2SRT is the active app.
    case whenBatchFinishes
    /// The same notification, and only when at least one output failed.
    case onlyOnFailure
    case never
}

/// What to do when the destination `.srt` is already on disk.
public enum ExistingSubtitleAction: String, Equatable, Sendable {
    /// Replace the existing file.
    case overwrite
    /// Write `Name 2.srt`, then `Name 3.srt`, and so on.
    case addNumber
    /// Leave the existing file alone and do not convert this one.
    case skip
}

/// Choices the window remembers between launches.
///
/// Italics stay off unless the person turns the experimental option on. That
/// matches the `pgs2srt --italics` flag: the lean check is the same opt-in.
public struct ConversionPreferences: Equatable, Sendable {
    public var placement: OutputPlacement
    public var language: String
    public var existingFile: ExistingSubtitleAction
    public var concurrency: Int
    public var experimentalItalics: Bool
    /// When on, each MKV asks which PGS track to extract. Off uses English, or the first PGS track.
    public var chooseMKVTrack: Bool
    /// `.immediately` writes the `.srt` when conversion finishes. `.afterReview` waits for Save.
    public var saveTiming: SaveTiming
    /// When the finish notification is allowed. The window summary is always shown.
    public var batchNotification: BatchNotificationPolicy
    /// When on, a cue whose first OCR pass is empty is recognized once more on a larger image.
    public var retryIfNoText: Bool
    /// When on, cues read below 60% confidence are marked to check. The `.srt` is unchanged.
    public var flagLowConfidence: Bool
    /// Settings "Metal GPU". Off keeps the automatic recognizer and a CGImage handoff.
    public var experimentalMetalGPU: Bool
    /// Settings › Experimental "Parallel cues". Off keeps the Recognition stepper.
    public var parallelCues: Bool
    /// Auto or Manual. Used only while `parallelCues` is on. Missing key stays Auto.
    public var parallelCuesMode: ParallelScalingMode
    /// Manual cue workers. Settings stores 2…8. The plan clamps CLI values to 1…32.
    public var parallelCuesCount: Int
    /// Settings › Experimental "Parallel files". Off converts one file at a time.
    public var parallelFiles: Bool
    /// Auto or Manual. Used only while `parallelFiles` is on. Missing key stays Auto.
    public var parallelFilesMode: ParallelScalingMode
    /// Manual file workers. Settings stores 2…4. The plan clamps CLI values to 1…4.
    public var parallelFilesCount: Int

    public static let defaultLanguage = "en-US"
    public static let defaultRetryIfNoText = true
    public static let defaultConcurrency = 4
    public static let minimumConcurrency = 1
    public static let maximumConcurrency = 32
    public static let defaultParallelCuesCount = 4
    public static let defaultParallelFilesCount = 2
    public static let settingsMinimumParallelCues = 2
    public static let settingsMaximumParallelCues = 8
    public static let settingsMinimumParallelFiles = 2
    public static let settingsMaximumParallelFiles = 4

    public init(
        placement: OutputPlacement,
        language: String,
        existingFile: ExistingSubtitleAction,
        concurrency: Int,
        experimentalItalics: Bool,
        chooseMKVTrack: Bool = false,
        saveTiming: SaveTiming = .immediately,
        batchNotification: BatchNotificationPolicy = .whenBatchFinishes,
        retryIfNoText: Bool = defaultRetryIfNoText,
        flagLowConfidence: Bool = true,
        experimentalMetalGPU: Bool = false,
        parallelCues: Bool = false,
        parallelCuesMode: ParallelScalingMode = .auto,
        parallelCuesCount: Int = defaultParallelCuesCount,
        parallelFiles: Bool = false,
        parallelFilesMode: ParallelScalingMode = .auto,
        parallelFilesCount: Int = defaultParallelFilesCount
    ) {
        self.placement = placement
        self.language = language
        self.existingFile = existingFile
        self.concurrency = concurrency
        self.experimentalItalics = experimentalItalics
        self.chooseMKVTrack = chooseMKVTrack
        self.saveTiming = saveTiming
        self.batchNotification = batchNotification
        self.retryIfNoText = retryIfNoText
        self.flagLowConfidence = flagLowConfidence
        self.experimentalMetalGPU = experimentalMetalGPU
        self.parallelCues = parallelCues
        self.parallelCuesMode = parallelCuesMode
        self.parallelCuesCount = parallelCuesCount
        self.parallelFiles = parallelFiles
        self.parallelFilesMode = parallelFilesMode
        self.parallelFilesCount = parallelFilesCount
    }

    /// Off is the current recognizer. On is `metal-main` with a CGImage handoff.
    /// Parallel cues or Parallel files forces the automatic recognizer for that run.
    public var ocrRequest: OCRRequestRoute {
        if parallelCues || parallelFiles { return .automatic }
        return experimentalMetalGPU ? .settingsMetalGPU : .automatic
    }

    public static let `default` = ConversionPreferences(
        placement: .nextToSource,
        language: defaultLanguage,
        existingFile: .overwrite,
        concurrency: defaultConcurrency,
        experimentalItalics: false,
        chooseMKVTrack: false,
        saveTiming: .immediately,
        batchNotification: .whenBatchFinishes,
        retryIfNoText: defaultRetryIfNoText,
        flagLowConfidence: true,
        experimentalMetalGPU: false,
        parallelCues: false,
        parallelCuesMode: .auto,
        parallelCuesCount: defaultParallelCuesCount,
        parallelFiles: false,
        parallelFilesMode: .auto,
        parallelFilesCount: defaultParallelFilesCount
    )

    /// Language, concurrency, and folder text the queue can use without further checks.
    public var normalized: ConversionPreferences {
        var copy = self
        let trimmedLanguage = language.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.language = trimmedLanguage.isEmpty ? Self.defaultLanguage : trimmedLanguage
        copy.concurrency = min(Self.maximumConcurrency, max(Self.minimumConcurrency, concurrency))
        copy.parallelCuesCount = min(
            Self.settingsMaximumParallelCues,
            max(Self.settingsMinimumParallelCues, parallelCuesCount)
        )
        copy.parallelFilesCount = min(
            Self.settingsMaximumParallelFiles,
            max(Self.settingsMinimumParallelFiles, parallelFilesCount)
        )
        if case let .folder(path) = placement {
            copy.placement = .folder(path.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return copy
    }
}

/// UserDefaults keys shared by the window and the tests.
public enum ConversionPreferenceKey {
    public static let placement = "outputPlacement"
    public static let folder = "outputFolder"
    public static let language = "recognitionLanguage"
    public static let existingFile = "existingFileAction"
    public static let concurrency = "concurrency"
    public static let italics = "experimentalItalics"
    public static let chooseMKVTrack = "chooseMKVTrack"
    public static let saveTiming = "saveTiming"
    public static let batchNotification = "batchNotification"
    public static let retryIfNoText = "retryIfNoText"
    public static let flagLowConfidence = "flagLowConfidence"
    /// Missing key stays off. The switch lives under Settings › Experimental.
    public static let metalGPU = "experimental.metalGPU"
    /// Missing key stays off.
    public static let parallelCues = "experimental.parallelCues"
    /// `auto` or `manual`. Missing key stays `auto`.
    public static let parallelCuesMode = "experimental.parallelCuesMode"
    /// Used only while Parallel cues is Manual.
    public static let parallelCuesCount = "experimental.parallelCuesCount"
    /// Missing key stays off.
    public static let parallelFiles = "experimental.parallelFiles"
    /// `auto` or `manual`. Missing key stays `auto`.
    public static let parallelFilesMode = "experimental.parallelFilesMode"
    /// Used only while Parallel files is Manual.
    public static let parallelFilesCount = "experimental.parallelFilesCount"

    public static let placementNextToSource = "nextToSource"
    public static let placementFolder = "folder"
}

/// Reads and writes `ConversionPreferences` with UserDefaults.
public enum ConversionPreferenceStore {
    public static func load(from defaults: UserDefaults) -> ConversionPreferences {
        let preferences = read(from: defaults).normalized
        let raw = read(from: defaults)
        if preferences != raw {
            save(preferences, to: defaults)
        }
        return preferences
    }

    public static func save(_ preferences: ConversionPreferences, to defaults: UserDefaults) {
        let preferences = preferences.normalized
        switch preferences.placement {
        case .nextToSource:
            defaults.set(ConversionPreferenceKey.placementNextToSource, forKey: ConversionPreferenceKey.placement)
        case let .folder(path):
            defaults.set(ConversionPreferenceKey.placementFolder, forKey: ConversionPreferenceKey.placement)
            defaults.set(path, forKey: ConversionPreferenceKey.folder)
        }
        // Next to the source leaves the saved folder path alone, so switching back does not forget it.
        defaults.set(preferences.language, forKey: ConversionPreferenceKey.language)
        defaults.set(preferences.existingFile.rawValue, forKey: ConversionPreferenceKey.existingFile)
        defaults.set(preferences.concurrency, forKey: ConversionPreferenceKey.concurrency)
        defaults.set(preferences.experimentalItalics, forKey: ConversionPreferenceKey.italics)
        defaults.set(preferences.chooseMKVTrack, forKey: ConversionPreferenceKey.chooseMKVTrack)
        defaults.set(preferences.saveTiming.rawValue, forKey: ConversionPreferenceKey.saveTiming)
        defaults.set(preferences.batchNotification.rawValue, forKey: ConversionPreferenceKey.batchNotification)
        defaults.set(preferences.retryIfNoText, forKey: ConversionPreferenceKey.retryIfNoText)
        defaults.set(preferences.flagLowConfidence, forKey: ConversionPreferenceKey.flagLowConfidence)
        defaults.set(preferences.experimentalMetalGPU, forKey: ConversionPreferenceKey.metalGPU)
        defaults.set(preferences.parallelCues, forKey: ConversionPreferenceKey.parallelCues)
        defaults.set(preferences.parallelCuesMode.rawValue, forKey: ConversionPreferenceKey.parallelCuesMode)
        defaults.set(preferences.parallelCuesCount, forKey: ConversionPreferenceKey.parallelCuesCount)
        defaults.set(preferences.parallelFiles, forKey: ConversionPreferenceKey.parallelFiles)
        defaults.set(preferences.parallelFilesMode.rawValue, forKey: ConversionPreferenceKey.parallelFilesMode)
        defaults.set(preferences.parallelFilesCount, forKey: ConversionPreferenceKey.parallelFilesCount)
    }

    private static func read(from defaults: UserDefaults) -> ConversionPreferences {
        let placement: OutputPlacement
        let placementRaw = defaults.string(forKey: ConversionPreferenceKey.placement)
        if placementRaw == ConversionPreferenceKey.placementFolder {
            placement = .folder(defaults.string(forKey: ConversionPreferenceKey.folder) ?? "")
        } else {
            placement = .nextToSource
        }
        let language = defaults.string(forKey: ConversionPreferenceKey.language) ?? ConversionPreferences.defaultLanguage
        let existing = ExistingSubtitleAction(
            rawValue: defaults.string(forKey: ConversionPreferenceKey.existingFile) ?? ""
        ) ?? .overwrite
        let concurrency: Int
        if defaults.object(forKey: ConversionPreferenceKey.concurrency) == nil {
            concurrency = ConversionPreferences.defaultConcurrency
        } else {
            concurrency = defaults.integer(forKey: ConversionPreferenceKey.concurrency)
        }
        let italics = defaults.bool(forKey: ConversionPreferenceKey.italics)
        let chooseMKVTrack = defaults.bool(forKey: ConversionPreferenceKey.chooseMKVTrack)
        let saveTiming = SaveTiming(rawValue: defaults.string(forKey: ConversionPreferenceKey.saveTiming) ?? "") ?? .immediately
        let batchNotification = BatchNotificationPolicy(
            rawValue: defaults.string(forKey: ConversionPreferenceKey.batchNotification) ?? ""
        ) ?? .whenBatchFinishes
        // A missing key stays on. `bool(forKey:)` would treat "never stored" as off.
        let retryIfNoText = defaults.object(forKey: ConversionPreferenceKey.retryIfNoText) as? Bool ?? true
        // Missing key stays on. `bool(forKey:)` would treat that as off.
        let flagLowConfidence: Bool
        if defaults.object(forKey: ConversionPreferenceKey.flagLowConfidence) == nil {
            flagLowConfidence = true
        } else {
            flagLowConfidence = defaults.bool(forKey: ConversionPreferenceKey.flagLowConfidence)
        }
        // A missing key stays off. `bool(forKey:)` would also be off, and this keeps that explicit.
        let experimentalMetalGPU: Bool
        if defaults.object(forKey: ConversionPreferenceKey.metalGPU) == nil {
            experimentalMetalGPU = false
        } else {
            experimentalMetalGPU = defaults.bool(forKey: ConversionPreferenceKey.metalGPU)
        }
        let parallelCues = storedBool(defaults, ConversionPreferenceKey.parallelCues)
        let parallelCuesMode = ParallelScalingMode(
            rawValue: defaults.string(forKey: ConversionPreferenceKey.parallelCuesMode) ?? ""
        ) ?? .auto
        let parallelCuesCount = storedInt(
            defaults,
            ConversionPreferenceKey.parallelCuesCount,
            fallback: ConversionPreferences.defaultParallelCuesCount
        )
        let parallelFiles = storedBool(defaults, ConversionPreferenceKey.parallelFiles)
        let parallelFilesMode = ParallelScalingMode(
            rawValue: defaults.string(forKey: ConversionPreferenceKey.parallelFilesMode) ?? ""
        ) ?? .auto
        let parallelFilesCount = storedInt(
            defaults,
            ConversionPreferenceKey.parallelFilesCount,
            fallback: ConversionPreferences.defaultParallelFilesCount
        )
        return ConversionPreferences(
            placement: placement,
            language: language,
            existingFile: existing,
            concurrency: concurrency,
            experimentalItalics: italics,
            chooseMKVTrack: chooseMKVTrack,
            saveTiming: saveTiming,
            batchNotification: batchNotification,
            retryIfNoText: retryIfNoText,
            flagLowConfidence: flagLowConfidence,
            experimentalMetalGPU: experimentalMetalGPU,
            parallelCues: parallelCues,
            parallelCuesMode: parallelCuesMode,
            parallelCuesCount: parallelCuesCount,
            parallelFiles: parallelFiles,
            parallelFilesMode: parallelFilesMode,
            parallelFilesCount: parallelFilesCount
        )
    }

    private static func storedBool(_ defaults: UserDefaults, _ key: String) -> Bool {
        if defaults.object(forKey: key) == nil { return false }
        return defaults.bool(forKey: key)
    }

    private static func storedInt(_ defaults: UserDefaults, _ key: String, fallback: Int) -> Int {
        if defaults.object(forKey: key) == nil { return fallback }
        return defaults.integer(forKey: key)
    }
}

extension ConversionPreferences {
    /// The plan inputs for these settings. The footer, the debug log, and the queue share this.
    public func parallelRequest(probedCores: Int) -> ParallelWorkRequest {
        ParallelWorkRequest(
            parallelCues: parallelCues,
            cuesMode: parallelCuesMode,
            cuesManualCount: parallelCuesCount,
            parallelFiles: parallelFiles,
            filesMode: parallelFilesMode,
            filesManualCount: parallelFilesCount,
            recognitionConcurrency: concurrency,
            probedCores: probedCores
        )
    }

    /// “4 pictures at a time”, or “3 files × 4 pictures” when several files run together.
    public func workloadSummary(probedCores: Int) -> String {
        ParallelWorkPlan.resolve(parallelRequest(probedCores: probedCores)).workloadSummary
    }

    /// Recognition stepper caption. “One at a time” is said only while Parallel files is off.
    public static func recognitionPicturesCaption(parallelFiles: Bool) -> String {
        if parallelFiles {
            return "1 to 8. This is how many pictures of each file are read together."
        }
        return "1 to 8. Files still convert one at a time; this is how many pictures of the current file are read together."
    }

    /// One line for the debug log. A folder path is still full here; the log shortens the home folder.
    public var logDescription: String {
        logDescription(probedCores: MachineCoreProbe.performanceCores())
    }

    public func logDescription(probedCores: Int) -> String {
        let place: String
        switch placement {
        case .nextToSource:
            place = "next to the source file"
        case let .folder(path):
            place = path.isEmpty ? "a folder that has not been chosen" : "folder \(path)"
        }
        let existing: String
        switch existingFile {
        case .overwrite:
            existing = "overwrite"
        case .addNumber:
            existing = "add a number"
        case .skip:
            existing = "skip"
        }
        let italics = experimentalItalics ? "on" : "off"
        let retry = retryIfNoText ? "on" : "off"
        let choose = chooseMKVTrack ? "on" : "off"
        let flag = flagLowConfidence ? "on" : "off"
        let metal = experimentalMetalGPU ? "on" : "off"
        let cues = Self.parallelText(on: parallelCues, mode: parallelCuesMode, count: parallelCuesCount)
        let files = Self.parallelText(on: parallelFiles, mode: parallelFilesMode, count: parallelFilesCount)
        let when = saveTiming == .afterReview ? "hold for review" : "save right away"
        let notifications: String
        switch batchNotification {
        case .whenBatchFinishes:
            notifications = "when a batch finishes"
        case .onlyOnFailure:
            notifications = "only when something fails"
        case .never:
            notifications = "off"
        }
        let workload = workloadSummary(probedCores: probedCores)
        return "language \(language), save \(place), if the .srt exists \(existing), \(workload), italics \(italics), choose MKV track \(choose), after conversion \(when), notifications \(notifications), retry if no text \(retry), flag lines below 60% \(flag), metal GPU \(metal), parallel cues \(cues), parallel files \(files)"
    }

    private static func parallelText(on: Bool, mode: ParallelScalingMode, count: Int) -> String {
        guard on else { return "off" }
        switch mode {
        case .auto:
            return "auto"
        case .manual:
            return "manual \(count)"
        }
    }
}
