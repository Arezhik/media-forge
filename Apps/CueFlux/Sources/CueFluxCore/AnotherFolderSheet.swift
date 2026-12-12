import Foundation

public struct AnotherFolderSpace: Equatable, Sendable {
    public let name: String
    public let neededBytes: Int64
    public let freeBytes: Int64?
    public let enough: Bool
    public let shortfallBytes: Int64

    public init(
        name: String,
        neededBytes: Int64,
        freeBytes: Int64?,
        enough: Bool,
        shortfallBytes: Int64
    ) {
        self.name = name
        self.neededBytes = neededBytes
        self.freeBytes = freeBytes
        self.enough = enough
        self.shortfallBytes = shortfallBytes
    }
}

public struct AnotherFolderSheetInfo: Equatable, Sendable {
    public let status: ChosenFolderStatus
    public let chosenFolderName: String
    public let chosenDriveName: String
    public let chosenPath: String?
    public let destinationPath: String?
    public let nameUsedNote: String?
    public let destinationSpace: AnotherFolderSpace?

    public init(
        status: ChosenFolderStatus,
        chosenFolderName: String,
        chosenDriveName: String,
        chosenPath: String?,
        destinationPath: String?,
        nameUsedNote: String?,
        destinationSpace: AnotherFolderSpace?
    ) {
        self.status = status
        self.chosenFolderName = chosenFolderName
        self.chosenDriveName = chosenDriveName
        self.chosenPath = chosenPath
        self.destinationPath = destinationPath
        self.nameUsedNote = nameUsedNote
        self.destinationSpace = destinationSpace
    }

    /// Shown only when another scanned folder already owns the base name.
    public static func nameUsedNote(baseName: String, chosenFolderName: String, resolvedName: String) -> String {
        "“\(baseName)” is already used in “\(chosenFolderName)” by another folder. These originals go to “\(resolvedName)” instead, kept separate."
    }

    public static func make(
        status: ChosenFolderStatus,
        chosenFolder: URL?,
        chosenFolderName: String,
        chosenDriveName: String,
        plan: ChosenFolderDestinationPlan?,
        destinationSpace: AnotherFolderSpace?
    ) -> AnotherFolderSheetInfo {
        let note: String?
        if status.isReady, let plan, plan.baseTakenByAnotherFolder {
            note = nameUsedNote(
                baseName: plan.baseName,
                chosenFolderName: chosenFolderName,
                resolvedName: plan.resolvedName
            )
        } else {
            note = nil
        }
        let destinationPath = status.isReady ? plan?.destinationRoot.path : nil
        return AnotherFolderSheetInfo(
            status: status,
            chosenFolderName: chosenFolderName,
            chosenDriveName: chosenDriveName,
            chosenPath: chosenFolder?.path,
            destinationPath: destinationPath,
            nameUsedNote: note,
            destinationSpace: destinationSpace
        )
    }

    /// Nil on the source drive. Otherwise reports whether the destination has room.
    public static func destinationSpace(
        neededBytes: Int64,
        destination: DriveSnapshot,
        sourceDriveKeys: Set<String>
    ) -> AnotherFolderSpace? {
        guard !sourceDriveKeys.contains(destination.key) else { return nil }
        let free = destination.freeBytes
        let enough = free == nil || (free ?? 0) >= neededBytes
        let shortfall = max(Int64(0), neededBytes - (free ?? neededBytes))
        return AnotherFolderSpace(
            name: destination.name,
            neededBytes: neededBytes,
            freeBytes: free,
            enough: enough,
            shortfallBytes: shortfall
        )
    }
}

extension OptimizeSheetBuilder {
    public static func content(
        files: [ScannedFile],
        originals: OriginalsMode,
        drive: (URL) -> DriveSnapshot,
        anotherFolder: AnotherFolderSheetInfo?
    ) -> OptimizeSheetContent {
        var sheet = content(files: files, originals: originals, drive: drive)
        guard originals == .chosenFolder, let anotherFolder else { return sheet }
        sheet.anotherFolder = anotherFolder
        if !anotherFolder.status.isReady || anotherFolder.destinationSpace?.enough == false {
            sheet.blocked = true
        }
        return sheet
    }
}

extension ChosenFolderStatus {
    /// True for `.ready(destinationRoot:)` whatever the URL.
    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}
