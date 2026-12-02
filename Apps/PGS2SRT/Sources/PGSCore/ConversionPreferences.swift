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

    public static let defaultLanguage = "en-US"
    public static let defaultRetryIfNoText = true
    public static let defaultConcurrency = 4
    public static let minimumConcurrency = 1
    public static let maximumConcurrency = 32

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
        experimentalMetalGPU: Bool = false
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
    }

    /// Off is the current recognizer. On is `metal-main` with a CGImage handoff.
    public var ocrRequest: OCRRequestRoute {
        experimentalMetalGPU ? .settingsMetalGPU : .automatic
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
        experimentalMetalGPU: false
    )

    /// Language, concurrency, and folder text the queue can use without further checks.
    public var normalized: ConversionPreferences {
        var copy = self
        let trimmedLanguage = language.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.language = trimmedLanguage.isEmpty ? Self.defaultLanguage : trimmedLanguage
        copy.concurrency = min(Self.maximumConcurrency, max(Self.minimumConcurrency, concurrency))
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
            experimentalMetalGPU: experimentalMetalGPU
        )
    }
}

extension ConversionPreferences {
    /// One line for the debug log. A folder path is still full here; the log shortens the home folder.
    public var logDescription: String {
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
        return "language \(language), save \(place), if the .srt exists \(existing), \(concurrency) pictures at a time, italics \(italics), choose MKV track \(choose), after conversion \(when), notifications \(notifications), retry if no text \(retry), flag lines below 60% \(flag), metal GPU \(metal)"
    }
}
