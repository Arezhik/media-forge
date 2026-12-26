import Foundation
#if os(macOS)
import Darwin
#endif

/// Free space must cover the largest checked file, one at a time, plus a small margin.
public enum OptimizeSpace {
    public static let multiplier = 1.05
    /// One mebibyte of spare room beyond the 5% headroom.
    public static let marginBytes: Int64 = 1_048_576

    /// `extraBytes` is room for a second full copy, used when a non-ASCII name has to be copied
    /// because a hard link could not be created.
    public static func bytesNeeded(largestFile: Int64, extraBytes: Int64 = 0) -> Int64 {
        let safe = max(Int64(0), largestFile)
        let scaled = (Double(safe) * multiplier).rounded(.up)
        let room = Int64.max - marginBytes
        let base: Int64
        if scaled >= Double(room) {
            base = Int64.max
        } else {
            base = Int64(scaled) + marginBytes
        }
        let extra = max(Int64(0), extraBytes)
        if base > Int64.max - extra { return Int64.max }
        return base + extra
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

/// Where an optimized file's original goes. Replace is never chosen by migration.
public enum OriginalsMode: String, Sendable, CaseIterable {
    case folder
    case trash
    case replace
    case chosenFolder

    public static let defaultsKey = "originalsMode"
    public static let legacyTrashKey = "moveOriginalsToTrash"

    /// A stored mode wins, including Replace. A present but unrecognized value becomes the Originals folder, even when the legacy Trash flag is on. An absent value still follows that flag.
    public static func migrated(newRaw: String?, oldTrashFlag: Bool?) -> OriginalsMode {
        if let newRaw {
            return OriginalsMode(rawValue: newRaw) ?? .folder
        }
        if oldTrashFlag == true { return .trash }
        return .folder
    }

    public var summaryText: String {
        switch self {
        case .folder:
            return "Originals folder"
        case .trash:
            return "Trash"
        case .replace:
            return "Replace in place"
        case .chosenFolder:
            return "Another folder"
        }
    }
}

public enum OptimizeFailureTag {
    public static let mkclean = "mkclean error"
    public static let verify = "Verify failed"
    public static let diskFull = "Disk full"
    public static let share = "Share disconnected"
    public static let changed = "File changed"
    public static let replace = "Couldn't replace"
    public static let timedOut = "Timed out"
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

    /// mkclean wrote nothing for the stall limit and was stopped. The original is unchanged.
    public static func timedOut() -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.timedOut,
            detail: "mkclean made no progress for 10 minutes, so CueFlux stopped it. The original wasn't changed."
        )
    }

    public static func couldNotMove(destination: String, reason: String) -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.replace,
            detail: "The original couldn't be moved to \(destination): \(reason). Nothing was replaced and the copy was deleted."
        )
    }

    public static func couldNotReplace(reason: String) -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.replace,
            detail: "The optimized copy couldn't be swapped in for the original: \(reason). The original wasn't changed and the copy was deleted."
        )
    }

    /// The chosen folder is missing. The original is unchanged.
    public static func anotherFolderUnavailable(displayName: String) -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.replace,
            detail: AnotherFolderCopy.unavailable(displayName)
        )
    }

    /// The move into the chosen folder failed. The original is unchanged.
    public static func anotherFolderMoveFailed(displayName: String, reason: String) -> OptimizeFailure {
        OptimizeFailure(
            tag: OptimizeFailureTag.replace,
            detail: AnotherFolderCopy.moveFailed(displayName, reason: reason)
        )
    }
}

public enum OptimizeActivity: Equatable, Sendable {
    case waiting
    /// Nil until the first `Progress` line. Verifying stays a separate indeterminate case.
    case optimizing(OptimizeProgress?)
    case verifying
    case optimized
    case failed(OptimizeFailure)
}

/// The window bar is `(completedFiles + fileFraction) / fileCount`.
public enum OptimizeBars {
    public static func windowFraction(completedFiles: Int, fileFraction: Double, fileCount: Int) -> Double {
        guard fileCount > 0 else { return 0 }
        let completed = Double(max(0, completedFiles))
        return min(1, (completed + fileFraction) / Double(fileCount))
    }

    /// The row draws a linear bar only after a pass line arrives. Verifying stays indeterminate.
    public static func showsDeterminateBar(_ activity: OptimizeActivity) -> Bool {
        if case let .optimizing(progress?) = activity {
            return progress.passCount > 0
        }
        return false
    }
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
        optimizable: Int,
        unreadable: Int,
        checked: Int,
        checkedSize: String,
        optimizableOnly: Bool
    ) -> String {
        var base: String
        if optimizableOnly {
            if total == 1 {
                base = "\(optimizable) of 1 file optimizable"
            } else {
                base = "\(optimizable) of \(total) files optimizable"
            }
            if unreadable > 0 {
                base += " · \(unreadable) unreadable hidden"
            }
        } else {
            let files = total == 1 ? "1 file" : "\(total) files"
            base = "\(files) · \(optimizable) optimizable"
            if unreadable > 0 {
                base += " · \(unreadable) unreadable"
            }
        }
        if checked > 0 {
            base += " · \(checked) checked · \(checkedSize)"
        }
        return base
    }
}

public enum NoTrashNote {
    public static let detail = "Originals will go to the Originals folder next to each file, even though Originals is set to Trash."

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

    public static func successDetail(
        movedToTrash: Bool,
        usedOriginals: Bool,
        replaced: Bool = false,
        anotherFolderRoot: String? = nil
    ) -> String {
        if let anotherFolderRoot {
            return "Originals are in \(anotherFolderRoot), with the same subfolders."
        }
        if replaced {
            return "Optimized files replaced the originals. No backup was kept."
        }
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
    /// Nil when free space could not be read. Zero is a real empty volume.
    public var freeBytes: Int64?

    public init(key: String, name: String, hasTrash: Bool, freeBytes: Int64?) {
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
    /// Set when free space is unknown. The sheet shows this instead of a shortfall.
    public var spaceCopy: String?

    public init(
        name: String,
        neededBytes: Int64,
        freeBytes: Int64,
        enough: Bool,
        usesTrash: Bool,
        shortfallBytes: Int64,
        originalsTitle: String,
        originalsCaption: String,
        spaceCopy: String? = nil
    ) {
        self.name = name
        self.neededBytes = neededBytes
        self.freeBytes = freeBytes
        self.enough = enough
        self.usesTrash = usesTrash
        self.shortfallBytes = shortfallBytes
        self.originalsTitle = originalsTitle
        self.originalsCaption = originalsCaption
        self.spaceCopy = spaceCopy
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
    /// Replace in place. The confirm button is destructive and is not the default.
    public var isReplace: Bool
    public var showReplaceWarning: Bool
    /// Option 4 sheet copy and destination space. Nil for the other Originals modes.
    public var anotherFolder: AnotherFolderSheetState?

    public static let lead = "CueFlux moves each file's Cues to the front with mkclean, checks the result, then replaces the file. One file at a time."
    public static let plexFootnote = "Plex shows Originals folders unless you exclude them in Plex. CueFlux skips them when it scans."
    public static let trashWarning = "Originals will go to the Trash. Emptying the Trash deletes them for good."
    public static let originalsTitle = "An “Originals” folder next to each file"
    public static let originalsCaption = "The optimized file keeps the original name and place."
    public static let trashTitle = "Move to the Trash"
    public static let trashCaption = "Set in Settings."
    public static let replaceTitle = "Replaced by the optimized file"
    public static let replaceCaption = "No backup is kept. Set in Settings."
    public static let replaceWarning = "**No backup is kept.** Each original is overwritten by its optimized copy and can't be recovered. CueFlux checks that the Cues are at the front before it replaces a file; if the check fails, the original stays as it is."
    public static let freeSpaceUnknown = "Free space unknown"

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
        spaceError: String?,
        isReplace: Bool = false,
        showReplaceWarning: Bool = false,
        anotherFolder: AnotherFolderSheetState? = nil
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
        self.isReplace = isReplace
        self.showReplaceWarning = showReplaceWarning
        self.anotherFolder = anotherFolder
    }
}

public enum OptimizeSheetBuilder {
    public static func content(
        files: [ScannedFile],
        originals: OriginalsMode,
        chosenFolder: URL? = nil,
        scannedRoot: URL? = nil,
        anotherFolderStatus: AnotherFolderStatus? = nil,
        destination: AnotherFolderDestinationSnapshot? = nil,
        volumeID: (@Sendable (URL) -> String?)? = nil,
        drive: (URL) -> DriveSnapshot
    ) -> OptimizeSheetContent {
        let checked = files.filter(\.isOptimizable)
        let count = checked.count
        let total = checked.reduce(Int64(0)) { $0 + $1.size }
        let title: String
        if count == 1, let name = checked.first?.name {
            title = "Optimize “\(name)”?"
        } else {
            title = "Optimize \(count) Files?"
        }
        let confirm: String
        if originals == .replace {
            confirm = count == 1 ? "Replace 1 File" : "Replace \(count) Files"
        } else if count == 1 {
            confirm = "Optimize 1 File"
        } else {
            confirm = "Optimize \(count) Files"
        }

        var groups: [String: (snapshot: DriveSnapshot, files: [ScannedFile])] = [:]
        var order: [String] = []
        var driveByVolume: [String: DriveSnapshot] = [:]
        for file in checked {
            let snapshot = OptimizeDriveGrouping.snapshot(for: file.url, cache: &driveByVolume, drive: drive)
            if groups[snapshot.key] == nil {
                order.append(snapshot.key)
                groups[snapshot.key] = (snapshot, [])
            }
            groups[snapshot.key]?.files.append(file)
        }

        var prepared: [(snapshot: DriveSnapshot, files: [ScannedFile], needed: Int64, volumeID: String?)] = []
        for key in order {
            guard let group = groups[key] else { continue }
            let largest = group.files.map(\.size).max() ?? 0
            let needed = OptimizeSpace.bytesNeeded(largestFile: largest)
            let volume = group.files.first.flatMap { volumeID?($0.url) }
            prepared.append((group.snapshot, group.files, needed, volume))
        }

        let anotherState: AnotherFolderSheetState?
        if originals == .chosenFolder {
            let sourceDrives = prepared.map { item in
                AnotherFolderSourceDrive(
                    volumeID: item.volumeID,
                    name: item.snapshot.name,
                    neededBytes: item.needed,
                    freeBytes: item.snapshot.freeBytes ?? 0,
                    freeKnown: item.snapshot.freeBytes != nil
                )
            }
            let checkedFiles = checked.map { AnotherFolderCheckedFile(url: $0.url, size: $0.size) }
            anotherState = AnotherFolderSheet.state(
                files: checkedFiles,
                status: anotherFolderStatus ?? .noFolder,
                chosenFolder: chosenFolder,
                scannedRoot: scannedRoot,
                destination: destination,
                sourceDrives: sourceDrives,
                volumeID: volumeID ?? { _ in nil }
            )
        } else {
            anotherState = nil
        }
        let adjusted = anotherState?.sourceDrives ?? []

        var lines: [OptimizeDriveLine] = []
        var errors: [String] = []
        for (index, item) in prepared.enumerated() {
            let needed = index < adjusted.count ? adjusted[index].neededBytes : item.needed
            let free = item.snapshot.freeBytes
            let enough: Bool
            let shortfall: Int64
            let spaceCopy: String?
            if let free {
                enough = free >= needed
                shortfall = max(0, needed - free)
                spaceCopy = nil
            } else {
                enough = true
                shortfall = 0
                spaceCopy = OptimizeSheetContent.freeSpaceUnknown
            }
            let usesTrash = originals == .trash && item.snapshot.hasTrash
            let copy: (title: String, caption: String)
            if let row = anotherState?.originals {
                let caption = [row.captionLine1, row.captionLine2]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                copy = (row.value, caption)
            } else {
                copy = originalsCopy(
                    name: item.snapshot.name,
                    originals: originals,
                    hasTrash: item.snapshot.hasTrash
                )
            }
            lines.append(
                OptimizeDriveLine(
                    name: item.snapshot.name,
                    neededBytes: needed,
                    freeBytes: free ?? 0,
                    enough: enough,
                    usesTrash: usesTrash,
                    shortfallBytes: shortfall,
                    originalsTitle: copy.title,
                    originalsCaption: copy.caption,
                    spaceCopy: spaceCopy
                )
            )
            if !enough {
                errors.append("“\(item.snapshot.name)”")
            }
        }

        let showTrash = lines.contains { $0.usesTrash }
        let showPlex = originals != .replace && originals != .chosenFolder && lines.contains { !$0.usesTrash }
        let blocked = lines.contains { !$0.enough } || (anotherState?.blocked ?? false)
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
            spaceError: spaceError,
            isReplace: originals == .replace,
            showReplaceWarning: originals == .replace,
            anotherFolder: anotherState
        )
    }

    private static func originalsCopy(
        name: String,
        originals: OriginalsMode,
        hasTrash: Bool
    ) -> (title: String, caption: String) {
        switch originals {
        case .replace:
            return (OptimizeSheetContent.replaceTitle, OptimizeSheetContent.replaceCaption)
        case .trash where hasTrash:
            return (OptimizeSheetContent.trashTitle, OptimizeSheetContent.trashCaption)
        case .trash:
            let caption = "“\(name)” has no Trash, so originals go to Originals even though Originals is set to Trash."
            return (OptimizeSheetContent.originalsTitle, caption)
        case .folder:
            return (OptimizeSheetContent.originalsTitle, OptimizeSheetContent.originalsCaption)
        case .chosenFolder:
            return ("No folder chosen", "Originals need a destination.")
        }
    }
}

/// Picks a free-space reading. Resource-key zeros count as missing. A statfs zero is real.
public enum VolumeFreeSpace {
    public static func choose(important: Int64?, available: Int64?, statfs: Int64?) -> Int64? {
        let importantBytes = usableCapacity(important)
        let availableBytes = usableCapacity(available)
        switch (importantBytes, availableBytes) {
        case let (left?, right?):
            return max(left, right)
        case let (left?, nil):
            return left
        case let (nil, right?):
            return right
        case (nil, nil):
            guard let statfs, statfs >= 0 else { return nil }
            return statfs
        }
    }

    /// `f_bavail * f_bsize`. A zero factor is a real zero. Overflow saturates at `Int64.max`.
    public static func statfsProduct(blockSize: UInt64, availableBlocks: UInt64) -> Int64 {
        if blockSize == 0 || availableBlocks == 0 { return 0 }
        let product = blockSize.multipliedReportingOverflow(by: availableBlocks)
        if product.overflow || product.partialValue > UInt64(Int64.max) {
            return Int64.max
        }
        return Int64(product.partialValue)
    }

    public static func logLine(
        volume: String,
        important: Int64?,
        available: Int64?,
        statfs: Int64?,
        chosen: Int64?
    ) -> String {
        "Free space “\(volume)” important=\(field(important)) available=\(field(available)) statfs=\(field(statfs)) chosen=\(field(chosen))"
    }

    private static func usableCapacity(_ value: Int64?) -> Int64? {
        guard let value, value > 0 else { return nil }
        return value
    }

    private static func field(_ value: Int64?) -> String {
        guard let value else { return "missing" }
        return String(value)
    }
}

#if os(macOS)
public enum VolumeCapacity {
    private static let freeSpaceLog = FreeSpaceLog()

    public static func freeBytes(at url: URL) -> Int64? {
        let reading = read(url)
        freeSpaceLog.record(volumeKey: reading.volumeKey, line: reading.line) { line in
            DebugLog.shared.record(.mkv, line)
        }
        return reading.chosen
    }

    private struct Reading {
        var volumeKey: String
        var line: String
        var chosen: Int64?
    }

    private static func read(_ url: URL) -> Reading {
        let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
            .volumeURLKey,
            .volumeNameKey
        ])
        let important = int64(values?.volumeAvailableCapacityForImportantUsage)
        let available = int64(values?.volumeAvailableCapacity)
        let statfsBytes = statfsFreeBytes(url.path)
        let chosen = VolumeFreeSpace.choose(important: important, available: available, statfs: statfsBytes)
        let volumeName = displayName(values: values, url: url)
        let volumeKey = values?.volume?.standardizedFileURL.path ?? url.deletingLastPathComponent().path
        let line = VolumeFreeSpace.logLine(
            volume: volumeName,
            important: important,
            available: available,
            statfs: statfsBytes,
            chosen: chosen
        )
        return Reading(volumeKey: volumeKey, line: line, chosen: chosen)
    }

    private static func displayName(values: URLResourceValues?, url: URL) -> String {
        if let name = values?.volumeName, !name.isEmpty { return name }
        return url.deletingLastPathComponent().lastPathComponent
    }

    private static func int64<T: BinaryInteger>(_ value: T?) -> Int64? {
        guard let value else { return nil }
        return Int64(value)
    }

    private static func statfsFreeBytes(_ path: String) -> Int64? {
        var stats = statfs()
        guard path.withCString({ statfs($0, &stats) }) == 0 else { return nil }
        return VolumeFreeSpace.statfsProduct(
            blockSize: UInt64(stats.f_bsize),
            availableBlocks: UInt64(stats.f_bavail)
        )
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

/// One debug line per volume until the raw reading changes.
private final class FreeSpaceLog: @unchecked Sendable {
    private let lock = NSLock()
    private var lastLineByVolume: [String: String] = [:]

    func record(volumeKey: String, line: String, write: (String) -> Void) {
        lock.lock()
        let previous = lastLineByVolume[volumeKey]
        if previous != line {
            lastLineByVolume[volumeKey] = line
        }
        lock.unlock()
        if previous != line {
            write(line)
        }
    }
}
#endif

public enum VolumeTrashError: Error, Equatable {
    case noTrash
    case failed(String)
}

public enum HeaderCheckCopy {
    public static let label = "Include all optimizable files"

    public static func value(_ state: HeaderCheckState?) -> String {
        switch state {
        case .checked:
            return "checked"
        case .unchecked:
            return "unchecked"
        case .mixed:
            return "mixed"
        case nil:
            return "not available"
        }
    }

    public static let disabledHint = "Available when a scan has optimizable files."
}

public enum NothingToOptimize {
    public static func isShown(optimizableOnly: Bool, scanning: Bool, totalRows: Int, visibleRows: Int) -> Bool {
        optimizableOnly && !scanning && totalRows > 0 && visibleRows == 0
    }

    public static let title = "Nothing to Optimize"
    public static let body = "Every readable file in this folder already has its Cues at the front."

    public static func hiddenUnreadable(count: Int) -> String? {
        switch count {
        case 0:
            return nil
        case 1:
            return "1 unreadable file is hidden while Filter Optimizable is on."
        default:
            return "\(count) unreadable files are hidden while Filter Optimizable is on."
        }
    }

    public static let showAllTitle = "Show All Files"
}

public enum OptimizableToggleCopy {
    /// `visible` is the optimizable count, whether the toggle is on or off.
    public static func help(optimizableOnly: Bool, visible: Int, total: Int) -> String {
        if optimizableOnly {
            return "Showing only files that need optimizing. \(visible) of \(total) files. Click to show all."
        }
        return "Show only files that need optimizing. \(visible) of \(total) files."
    }

    public static func announcement(optimizableOnly: Bool, visible: Int, total: Int) -> String {
        if optimizableOnly {
            return "Showing \(visible) of \(total) files"
        }
        return "Showing all \(total) files"
    }

    public static func voiceOverValue(on: Bool, enabled: Bool) -> String {
        guard enabled else { return "not available" }
        return on ? "on" : "off"
    }

    public static let hint = "When on, the table lists only files that need optimization."
    public static let disabledHint = "Scan a folder first."
}
