import Foundation

/// One checked file the option-4 sheet counts toward destination space.
public struct AnotherFolderCheckedFile: Equatable, Sendable {
    public var url: URL
    public var size: Int64

    public init(url: URL, size: Int64) {
        self.url = url
        self.size = size
    }
}

/// Finder names and free space for the chosen folder's volume.
/// Home paths stay absolute here; the UI abbreviates them with `~`.
public struct AnotherFolderDestinationSnapshot: Equatable, Sendable {
    public var displayName: String
    public var driveDisplayName: String
    public var freeBytes: Int64?

    public init(displayName: String, driveDisplayName: String, freeBytes: Int64?) {
        self.displayName = displayName
        self.driveDisplayName = driveDisplayName
        self.freeBytes = freeBytes
    }
}

/// A source-drive space line before destination originals are added.
public struct AnotherFolderSourceDrive: Equatable, Sendable {
    public var volumeID: String?
    public var name: String
    public var neededBytes: Int64
    public var freeBytes: Int64
    /// False when free space could not be read. Unknown free space does not block.
    public var freeKnown: Bool

    public init(volumeID: String?, name: String, neededBytes: Int64, freeBytes: Int64, freeKnown: Bool) {
        self.volumeID = volumeID
        self.name = name
        self.neededBytes = neededBytes
        self.freeBytes = freeBytes
        self.freeKnown = freeKnown
    }
}

/// Originals row for option 4. Caption line 1 is a path; the link sits after caption line 2.
public struct AnotherFolderOriginalsRow: Equatable, Sendable {
    public var value: String
    public var captionLine1: String
    public var captionLine2: String
    public var linkTitle: String
    public var isRed: Bool

    public init(value: String, captionLine1: String, captionLine2: String, linkTitle: String, isRed: Bool) {
        self.value = value
        self.captionLine1 = captionLine1
        self.captionLine2 = captionLine2
        self.linkTitle = linkTitle
        self.isRed = isRed
    }
}

/// Destination space line. Present only when that volume is not already a source drive.
public struct AnotherFolderSpaceLine: Equatable, Sendable {
    public var value: String
    public var caption: String
    public var isRed: Bool
    public var neededBytes: Int64
    public var freeBytes: Int64
    public var shortfallBytes: Int64

    public init(
        value: String,
        caption: String,
        isRed: Bool,
        neededBytes: Int64,
        freeBytes: Int64,
        shortfallBytes: Int64
    ) {
        self.value = value
        self.caption = caption
        self.isRed = isRed
        self.neededBytes = neededBytes
        self.freeBytes = freeBytes
        self.shortfallBytes = shortfallBytes
    }
}

/// Option-4 Optimize sheet copy and destination space.
/// `sourceDrives` is the input lines after originals that move onto a source drive are included.
public struct AnotherFolderSheetState: Equatable, Sendable {
    public var originals: AnotherFolderOriginalsRow
    public var destinationSpace: AnotherFolderSpaceLine?
    public var blockedNote: String?
    public var blocked: Bool
    /// Destination root D when the folder is ready. Nil for the earlier blocked cases.
    public var destinationRoot: String?
    public var sourceDrives: [AnotherFolderSourceDrive]

    public init(
        originals: AnotherFolderOriginalsRow,
        destinationSpace: AnotherFolderSpaceLine?,
        blockedNote: String?,
        blocked: Bool,
        destinationRoot: String?,
        sourceDrives: [AnotherFolderSourceDrive]
    ) {
        self.originals = originals
        self.destinationSpace = destinationSpace
        self.blockedNote = blockedNote
        self.blocked = blocked
        self.destinationRoot = destinationRoot
        self.sourceDrives = sourceDrives
    }
}

/// Pure builder for the option-4 sheet. First match wins:
/// no folder, unavailable, inside, is the scanned folder, parent, not writable, then not enough space.
public enum AnotherFolderSheet {
    public static let changeLink = "Change…"
    public static let chooseLink = "Choose…"

    public static func state(
        files: [AnotherFolderCheckedFile],
        status: AnotherFolderStatus,
        chosenFolder: URL?,
        scannedRoot: URL?,
        destination: AnotherFolderDestinationSnapshot?,
        sourceDrives: [AnotherFolderSourceDrive],
        volumeID: @Sendable (URL) -> String?
    ) -> AnotherFolderSheetState {
        switch status {
        case .noFolder:
            return blocked(
                value: "No folder chosen",
                captionLine1: "Originals need a destination.",
                captionLine2: "Set in Preferences.",
                linkTitle: chooseLink,
                note: boldFirst(
                    "No folder is chosen for originals.",
                    "Choose one in Preferences, or select a different Originals option. No files were changed."
                ),
                sourceDrives: sourceDrives
            )
        case .unavailable(let name):
            return blocked(
                value: "Folder not available",
                captionLine1: path(chosenFolder),
                captionLine2: "Set in Preferences.",
                linkTitle: changeLink,
                note: boldFirst(
                    "“\(name)” isn’t available.",
                    "Connect the drive or choose another folder for originals. No files were changed."
                ),
                sourceDrives: sourceDrives
            )
        case .inside:
            let chosenName = chosenDisplayName(destination: destination, chosenFolder: chosenFolder)
            let scannedName = folderName(scannedRoot)
            return blocked(
                value: "Folder not allowed",
                captionLine1: path(chosenFolder),
                captionLine2: "",
                linkTitle: changeLink,
                note: boldFirst(
                    "“\(chosenName)” is inside the scanned folder.",
                    "Originals can’t go there, because they could be scanned again. Choose a folder outside “\(scannedName)”. No files were changed."
                ),
                sourceDrives: sourceDrives
            )
        case .isScanned:
            let name = folderName(scannedRoot).isEmpty ? folderName(chosenFolder) : folderName(scannedRoot)
            return blocked(
                value: "Folder not allowed",
                captionLine1: path(chosenFolder),
                captionLine2: "",
                linkTitle: changeLink,
                note: boldFirst(
                    "“\(name)” is the scanned folder.",
                    "Originals can’t go there, because they could be scanned again. Choose a different folder. No files were changed."
                ),
                sourceDrives: sourceDrives
            )
        case .parentOfScanned:
            let scannedName = folderName(scannedRoot)
            return blocked(
                value: "Folder not allowed",
                captionLine1: path(chosenFolder),
                captionLine2: "",
                linkTitle: changeLink,
                note: boldFirst(
                    "Originals would land in “\(scannedName)” itself.",
                    "They keep the scanned folder’s name, so they would sit next to the optimized files. Choose a different folder. No files were changed."
                ),
                sourceDrives: sourceDrives
            )
        case .notWritable(let name):
            return blocked(
                value: "Folder not writable",
                captionLine1: path(chosenFolder),
                captionLine2: "",
                linkTitle: changeLink,
                note: boldFirst(
                    "“\(name)” can’t be written to.",
                    "Check its permissions or choose another folder for originals. No files were changed."
                ),
                sourceDrives: sourceDrives
            )
        case .ready(let root):
            return ready(
                files: files,
                root: root,
                chosenFolder: chosenFolder,
                destination: destination,
                sourceDrives: sourceDrives,
                volumeID: volumeID
            )
        }
    }

    // MARK: - Ready and destination space

    private static func ready(
        files: [AnotherFolderCheckedFile],
        root: URL,
        chosenFolder: URL?,
        destination: AnotherFolderDestinationSnapshot?,
        sourceDrives: [AnotherFolderSourceDrive],
        volumeID: @Sendable (URL) -> String?
    ) -> AnotherFolderSheetState {
        let chosenName = chosenDisplayName(destination: destination, chosenFolder: chosenFolder)
        let driveName = driveDisplayName(destination: destination)
        let row = AnotherFolderOriginalsRow(
            value: "Moved to “\(chosenName)” on “\(driveName)”",
            captionLine1: root.path,
            captionLine2: "Subfolders are kept. Set in Preferences.",
            linkTitle: changeLink,
            isRed: false
        )
        let pairs = files.map { (url: $0.url, size: $0.size) }
        let chosen = chosenFolder ?? root
        let needed = AnotherFolderTarget.destinationBytesNeeded(files: pairs, chosen: chosen, volumeID: volumeID)
        let destinationID = volumeID(chosen)
        let matchesSource = sourceDrives.contains { drive in
            guard let destinationID, let sourceID = drive.volumeID else { return false }
            return destinationID == sourceID
        }

        // Same volume as every file that moves: destinationBytesNeeded is 0, so no extra room.
        guard needed > 0 else {
            return AnotherFolderSheetState(
                originals: row,
                destinationSpace: nil,
                blockedNote: nil,
                blocked: false,
                destinationRoot: root.path,
                sourceDrives: sourceDrives
            )
        }

        // Destination is already a source drive: no extra line. Add the originals that move there.
        if matchesSource {
            var drives = sourceDrives
            var destinationShort = false
            if let index = drives.firstIndex(where: { drive in
                guard let destinationID, let sourceID = drive.volumeID else { return false }
                return destinationID == sourceID
            }) {
                drives[index].neededBytes = saturatingAdd(drives[index].neededBytes, needed)
                let drive = drives[index]
                destinationShort = drive.freeKnown && drive.freeBytes < drive.neededBytes
            }
            return AnotherFolderSheetState(
                originals: row,
                destinationSpace: nil,
                blockedNote: nil,
                blocked: destinationShort,
                destinationRoot: root.path,
                sourceDrives: drives
            )
        }

        let free = destination?.freeBytes
        let knownFree = free ?? 0
        let shortfall = free.map { max(Int64(0), needed - $0) } ?? 0
        let notEnough = free != nil && knownFree < needed
        let freeWords = free.map { "\(OptimizeSpace.about($0)) free." }
            ?? "\(OptimizeSheetContent.freeSpaceUnknown)."
        let space = AnotherFolderSpaceLine(
            value: notEnough ? "Not enough space" : "About \(OptimizeSpace.about(needed)) on “\(driveName)”",
            caption: notEnough
                ? "About \(OptimizeSpace.about(needed)) needed on “\(driveName)”. \(freeWords)"
                : "Room for every original that moves there. \(freeWords)",
            isRed: notEnough,
            neededBytes: needed,
            freeBytes: knownFree,
            shortfallBytes: shortfall
        )
        let note = notEnough
            ? "**Free up about \(OptimizeSpace.about(shortfall)) on “\(driveName)”, or check fewer or smaller files.**"
            : nil
        return AnotherFolderSheetState(
            originals: row,
            destinationSpace: space,
            blockedNote: note,
            blocked: notEnough,
            destinationRoot: root.path,
            sourceDrives: sourceDrives
        )
    }

    // MARK: - Copy

    private static func blocked(
        value: String,
        captionLine1: String,
        captionLine2: String,
        linkTitle: String,
        note: String,
        sourceDrives: [AnotherFolderSourceDrive]
    ) -> AnotherFolderSheetState {
        AnotherFolderSheetState(
            originals: AnotherFolderOriginalsRow(
                value: value,
                captionLine1: captionLine1,
                captionLine2: captionLine2,
                linkTitle: linkTitle,
                isRed: true
            ),
            destinationSpace: nil,
            blockedNote: note,
            blocked: true,
            destinationRoot: nil,
            sourceDrives: sourceDrives
        )
    }

    private static func boldFirst(_ sentence: String, _ rest: String) -> String {
        "**\(sentence)** \(rest)"
    }

    private static func path(_ url: URL?) -> String {
        url?.path ?? ""
    }

    private static func folderName(_ url: URL?) -> String {
        guard let url else { return "" }
        let name = url.lastPathComponent
        if name.isEmpty || name == "/" {
            return url.path
        }
        return name
    }

    private static func chosenDisplayName(
        destination: AnotherFolderDestinationSnapshot?,
        chosenFolder: URL?
    ) -> String {
        if let name = destination?.displayName, !name.isEmpty {
            return name
        }
        return folderName(chosenFolder)
    }

    private static func driveDisplayName(destination: AnotherFolderDestinationSnapshot?) -> String {
        destination?.driveDisplayName ?? ""
    }

    private static func saturatingAdd(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        if rhs > 0, lhs > Int64.max - rhs {
            return Int64.max
        }
        return lhs + rhs
    }
}
