import Foundation

/// Free space must cover the largest checked file, one at a time, plus a small margin.
public enum OptimizeSpace {
    public static let multiplier = 1.05
    /// One mebibyte of spare room beyond the 5% headroom.
    public static let marginBytes: Int64 = 1_048_576

    public static func bytesNeeded(largestFile: Int64) -> Int64 {
        let safe = max(Int64(0), largestFile)
        let scaled = (Double(safe) * multiplier).rounded(.up)
        let room = Int64.max - marginBytes
        if scaled >= Double(room) { return Int64.max }
        return Int64(scaled) + marginBytes
    }

    public static func shortfall(freeBytes: Int64, largestFile: Int64) -> Int64 {
        max(0, bytesNeeded(largestFile: largestFile) - freeBytes)
    }

    public static func isEnough(freeBytes: Int64, largestFile: Int64) -> Bool {
        freeBytes >= bytesNeeded(largestFile: largestFile)
    }

    /// Decimal file size, one decimal place, for the sheet's "about" figure.
    public static func about(_ bytes: Int64) -> String {
        let value = Double(max(bytes, 0))
        let scales: [(Double, String)] = [
            (1_000_000_000_000, "TB"),
            (1_000_000_000, "GB"),
            (1_000_000, "MB"),
            (1_000, "KB")
        ]
        for (scale, unit) in scales where value >= scale {
            let tenths = Int((value / scale * 10).rounded())
            let whole = tenths / 10
            let fraction = abs(tenths % 10)
            return "\(whole).\(fraction) \(unit)"
        }
        let noun = bytes == 1 ? "byte" : "bytes"
        return "\(max(bytes, 0)) \(noun)"
    }
}

public enum OptimizeFailureTag {
    public static let mkclean = "mkclean error"
    public static let verify = "Verify failed"
    public static let diskFull = "Disk full"
    public static let share = "Share disconnected"
    public static let changed = "File changed"
    public static let replace = "Couldn't replace"
}

/// §10 row tag and the full sentence used in the tooltip and the error banner.
public struct OptimizeFailure: Equatable, Sendable, Error {
    public var tag: String
    public var detail: String

    public init(tag: String, detail: String) {
        self.tag = tag
        self.detail = detail
    }

    public static func mkclean(code: Int32) -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.mkclean,
            detail: "mkclean stopped with an error (code \(code)). The original wasn't changed."
        )
    }

    public static func verify(_ reason: String) -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.verify,
            detail: "The optimized copy didn't pass the check: \(reason). The copy was deleted and the original wasn't changed."
        )
    }

    public static func diskFull(volume: String) -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.diskFull,
            detail: "“\(volume)” ran out of space while writing the temporary copy. The copy was deleted."
        )
    }

    public static func shareDropped(volume: String) -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.share,
            detail: "“\(volume)” disconnected. The file wasn't changed. Reconnect and try again."
        )
    }

    public static func fileChanged() -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.changed,
            detail: "The file changed while it was being optimized, so CueFlux didn't replace it."
        )
    }

    public static func couldNotMove(destination: String, reason: String) -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.replace,
            detail: "The original couldn't be moved to \(destination): \(reason). Nothing was replaced and the copy was deleted."
        )
    }
}

public enum OptimizeActivity: Equatable, Sendable {
    case waiting
    case optimizing(percent: Int?)
    case verifying
    case optimized
    case failed(OptimizeFailure)
}

public enum CheckboxHelp {
    public static func disabledReason(_ status: CuesStatus) -> String? {
        switch status {
        case .front:
            return "Cues are already at the front. Nothing to optimize."
        case let .unreadable(reason):
            return "CueFlux couldn't read this file: \(reason.text)."
        case .end, .missing, .corrupt:
            return nil
        }
    }

    public static func includeLabel(_ name: String) -> String {
        "Include \(name)"
    }
}

public enum OptimizeInteraction {
    public static func checkboxEnabled(file: ScannedFile, scanning: Bool, optimizing: Bool) -> Bool {
        if scanning || optimizing { return false }
        return file.isOptimizable
    }
}

public enum OptimizeFooter {
    public static func optimizing(_ current: Int, of total: Int, name: String) -> String {
        "Optimizing \(current) of \(total) · \(name)"
    }

    public static func finishing(_ name: String, optimized: Int, of total: Int) -> String {
        "Finishing “\(name)”, then stopping · \(optimized) of \(total) optimized"
    }

    public static func stopped(optimized: Int, of total: Int) -> String {
        "Stopped · \(optimized) of \(total) optimized"
    }
}

public enum ResultsFooterText {
    public static func summary(
        total: Int,
        flagged: Int,
        checked: Int,
        checkedSize: String,
        filter: ScanListFilter
    ) -> String {
        let base: String
        if filter == .needsOptimization {
            if total == 1 {
                base = "\(flagged) of 1 file needs optimization"
            } else {
                base = "\(flagged) of \(total) files need optimization"
            }
        } else {
            let files = total == 1 ? "1 file" : "\(total) files"
            let need = flagged == 1 ? "1 needs optimization" : "\(flagged) need optimization"
            base = "\(files) · \(need)"
        }
        if checked == 0 { return base }
        return "\(base) · \(checked) checked · \(checkedSize)"
    }
}

public enum NoTrashNote {
    public static let detail = "Originals will go to the Originals folder next to each file, even though Move originals to Trash is on."

    public static func title(drives: [String]) -> String {
        switch drives.count {
        case 0:
            return ""
        case 1:
            return "“\(drives[0])” has no Trash."
        case 2:
            return "“\(drives[0])” and “\(drives[1])” have no Trash."
        default:
            return "\(drives.count) drives have no Trash."
        }
    }
}

public enum OptimizeOutcomeCopy {
    public static func successTitle(count: Int) -> String {
        if count == 1 {
            return "Optimized 1 file. Its Cues are now at the front."
        }
        return "Optimized \(count) files. Their Cues are now at the front."
    }

    public static func successDetail(movedToTrash: Bool, usedOriginals: Bool) -> String {
        if movedToTrash && usedOriginals {
            return "Originals were moved to the Trash, except on drives with no Trash, where they're in Originals folders."
        }
        if movedToTrash {
            return "Originals were moved to the Trash."
        }
        return "Originals are in an Originals folder next to each file."
    }

    public static func errorTitle(failed: Int, total: Int) -> String {
        "\(failed) of \(total) files couldn't be optimized. Their originals weren't changed."
    }

    public static func errorDetail(reasons: [String]) -> String {
        var unique: [String] = []
        for reason in reasons where !unique.contains(reason) {
            unique.append(reason)
        }
        let listed = unique.joined(separator: " ")
        if listed.isEmpty {
            return "The failed files are still checked. Choose Optimize Selected… to try again."
        }
        return "\(listed) The failed files are still checked. Choose Optimize Selected… to try again."
    }
}

public struct OptimizeQuitPrompt: Equatable, Sendable {
    public var title: String
    public var message: String

    public static let buttons = ["Finish Current File", "Quit", "Cancel"]

    public init(title: String, message: String) {
        self.title = title
        self.message = message
    }

    public static func make(fileName: String, stopAlreadyPending: Bool) -> OptimizeQuitPrompt {
        let head = stopAlreadyPending
            ? "CueFlux is finishing “\(fileName)”, then stopping."
            : "CueFlux is optimizing “\(fileName)”."
        let message = "\(head) Choose Finish Current File to quit when it's done, or Quit to stop now and delete its unfinished copy. Files that are already optimized are kept, and no original is changed."
        return OptimizeQuitPrompt(title: "Optimizing is in progress", message: message)
    }
}

public struct DriveSnapshot: Equatable, Sendable {
    public var key: String
    public var name: String
    public var hasTrash: Bool
    public var freeBytes: Int64

    public init(key: String, name: String, hasTrash: Bool, freeBytes: Int64) {
        self.key = key
        self.name = name
        self.hasTrash = hasTrash
        self.freeBytes = freeBytes
    }
}

public struct OptimizeDriveLine: Equatable, Sendable {
    public var name: String
    public var neededBytes: Int64
    public var freeBytes: Int64
    public var enough: Bool
    public var usesTrash: Bool
    public var shortfallBytes: Int64
    public var originalsTitle: String
    public var originalsCaption: String

    public init(
        name: String,
        neededBytes: Int64,
        freeBytes: Int64,
        enough: Bool,
        usesTrash: Bool,
        shortfallBytes: Int64,
        originalsTitle: String,
        originalsCaption: String
    ) {
        self.name = name
        self.neededBytes = neededBytes
        self.freeBytes = freeBytes
        self.enough = enough
        self.usesTrash = usesTrash
        self.shortfallBytes = shortfallBytes
        self.originalsTitle = originalsTitle
        self.originalsCaption = originalsCaption
    }
}

public struct OptimizeSheetContent: Equatable, Sendable {
    public var title: String
    public var confirmTitle: String
    public var lead: String
    public var fileCount: Int
    public var totalBytes: Int64
    public var drives: [OptimizeDriveLine]
    public var showPlexFootnote: Bool
    public var showTrashWarning: Bool
    public var blocked: Bool
    public var spaceError: String?

    public static let lead = "CueFlux moves each file's Cues to the front with mkclean, checks the result, then replaces the file. One file at a time."
    public static let plexFootnote = "Plex shows Originals folders unless you exclude them in Plex. CueFlux skips them when it scans."
    public static let trashWarning = "Originals will go to the Trash. Emptying the Trash deletes them for good."
    public static let originalsTitle = "An “Originals” folder next to each file"
    public static let originalsCaption = "The optimized file keeps the original name and place."
    public static let trashTitle = "Move to the Trash"
    public static let trashCaption = "Set in Settings."

    public init(
        title: String,
        confirmTitle: String,
        lead: String,
        fileCount: Int,
        totalBytes: Int64,
        drives: [OptimizeDriveLine],
        showPlexFootnote: Bool,
        showTrashWarning: Bool,
        blocked: Bool,
        spaceError: String?
    ) {
        self.title = title
        self.confirmTitle = confirmTitle
        self.lead = lead
        self.fileCount = fileCount
        self.totalBytes = totalBytes
        self.drives = drives
        self.showPlexFootnote = showPlexFootnote
        self.showTrashWarning = showTrashWarning
        self.blocked = blocked
        self.spaceError = spaceError
    }
}

public enum OptimizeSheetBuilder {
    public static func content(
        files: [ScannedFile],
        moveOriginalsToTrash: Bool,
        drive: (URL) -> DriveSnapshot
    ) -> OptimizeSheetContent {
        let checked = files.filter(\.isOptimizable)
        let count = checked.count
        let total = checked.reduce(Int64(0)) { $0 + $1.size }
        let title: String
        let confirm: String
        if count == 1, let name = checked.first?.name {
            title = "Optimize “\(name)”?"
            confirm = "Optimize 1 File"
        } else {
            title = "Optimize \(count) Files?"
            confirm = "Optimize \(count) Files"
        }

        var groups: [String: (snapshot: DriveSnapshot, files: [ScannedFile])] = [:]
        var order: [String] = []
        for file in checked {
            let snapshot = drive(file.url)
            if groups[snapshot.key] == nil {
                order.append(snapshot.key)
                groups[snapshot.key] = (snapshot, [])
            }
            groups[snapshot.key]?.files.append(file)
        }

        var lines: [OptimizeDriveLine] = []
        var errors: [String] = []
        for key in order {
            guard let group = groups[key] else { continue }
            let largest = group.files.map(\.size).max() ?? 0
            let needed = OptimizeSpace.bytesNeeded(largestFile: largest)
            let enough = group.snapshot.freeBytes >= needed
            let usesTrash = moveOriginalsToTrash && group.snapshot.hasTrash
            let shortfall = max(0, needed - group.snapshot.freeBytes)
            let originals = originalsCopy(name: group.snapshot.name, usesTrash: usesTrash, moveOriginalsToTrash: moveOriginalsToTrash)
            lines.append(
                OptimizeDriveLine(
                    name: group.snapshot.name,
                    neededBytes: needed,
                    freeBytes: group.snapshot.freeBytes,
                    enough: enough,
                    usesTrash: usesTrash,
                    shortfallBytes: shortfall,
                    originalsTitle: originals.title,
                    originalsCaption: originals.caption
                )
            )
            if !enough {
                errors.append("“\(group.snapshot.name)”")
            }
        }

        let showTrash = lines.contains { $0.usesTrash }
        let showPlex = lines.contains { !$0.usesTrash }
        let blocked = lines.contains { !$0.enough }
        let spaceError: String?
        if errors.isEmpty {
            spaceError = nil
        } else if errors.count == 1, let line = lines.first(where: { !$0.enough }) {
            let amount = OptimizeSpace.about(line.shortfallBytes)
            spaceError = "Free up about \(amount) on “\(line.name)”, or check fewer or smaller files."
        } else {
            spaceError = "Free up space on \(errors.joined(separator: " and ")), or check fewer or smaller files."
        }

        return OptimizeSheetContent(
            title: title,
            confirmTitle: confirm,
            lead: OptimizeSheetContent.lead,
            fileCount: count,
            totalBytes: total,
            drives: lines,
            showPlexFootnote: showPlex,
            showTrashWarning: showTrash,
            blocked: blocked,
            spaceError: spaceError
        )
    }

    private static func originalsCopy(
        name: String,
        usesTrash: Bool,
        moveOriginalsToTrash: Bool
    ) -> (title: String, caption: String) {
        if usesTrash {
            return (OptimizeSheetContent.trashTitle, OptimizeSheetContent.trashCaption)
        }
        if moveOriginalsToTrash {
            let caption = "“\(name)” has no Trash, so originals go to Originals even though Move originals to Trash is on."
            return (OptimizeSheetContent.originalsTitle, caption)
        }
        return (OptimizeSheetContent.originalsTitle, OptimizeSheetContent.originalsCaption)
    }
}

#if os(macOS)
public enum VolumeCapacity {
    public static func freeBytes(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ])
        if let important = values?.volumeAvailableCapacityForImportantUsage {
            return Int64(important)
        }
        if let available = values?.volumeAvailableCapacity {
            return Int64(available)
        }
        return 0
    }

    public static func name(of url: URL) -> String {
        let values = try? url.resourceValues(forKeys: [.volumeNameKey])
        if let name = values?.volumeName, !name.isEmpty { return name }
        return url.deletingLastPathComponent().lastPathComponent
    }

    public static func snapshot(for url: URL, hasTrash: Bool) -> DriveSnapshot {
        let values = try? url.resourceValues(forKeys: [.volumeURLKey, .volumeNameKey])
        let key = values?.volume?.standardizedFileURL.path ?? url.deletingLastPathComponent().path
        return DriveSnapshot(key: key, name: name(of: url), hasTrash: hasTrash, freeBytes: freeBytes(at: url))
    }
}

public enum SystemVolumeTrash {
    public static func hasTrash(for url: URL) -> Bool {
        guard let trash = try? FileManager.default.url(
            for: .trashDirectory,
            in: .userDomainMask,
            appropriateFor: url,
            create: false
        ) else { return false }
        let fileVolume = try? url.resourceValues(forKeys: [.volumeURLKey]).volume
        let trashVolume = try? trash.resourceValues(forKeys: [.volumeURLKey]).volume
        if let fileVolume, let trashVolume {
            return fileVolume.standardizedFileURL.path == trashVolume.standardizedFileURL.path
        }
        return true
    }

    public static func trash(_ url: URL) throws -> URL {
        var result: NSURL?
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: &result)
        } catch {
            if isNoTrash(error) { throw VolumeTrashError.noTrash }
            throw VolumeTrashError.failed(error.localizedDescription)
        }
        return (result as URL?) ?? url
    }

    private static func isNoTrash(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && (ns.code == 3328 || ns.code == 518) {
            return true
        }
        return ns.localizedDescription.lowercased().contains("trash")
    }
}
#endif

public enum VolumeTrashError: Error, Equatable {
    case noTrash
    case failed(String)
}
