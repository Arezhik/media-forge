import Foundation

/// Builds the sheet data for the "Another folder" option from injected file-system facts.
public enum AnotherFolderAssembler {
    public static func info(
        chosenFolder: URL?,
        scanned: URL?,
        files: [ScannedFile],
        caseSensitive: Bool,
        exists: (URL) -> Bool,
        isWritable: (URL) -> Bool,
        displayName: (URL) -> String,
        snapshot: (URL) -> DriveSnapshot,
        volumeID: (URL) -> String?
    ) -> AnotherFolderSheetInfo {
        let status = ChosenFolderStatus.status(
            chosen: chosenFolder, scanned: scanned, caseSensitive: caseSensitive,
            exists: exists, isWritable: isWritable, displayName: displayName
        )
        var plan: ChosenFolderDestinationPlan?
        if let chosenFolder, let scanned {
            plan = ChosenFolderTarget(scannedRoot: scanned, chosenFolder: chosenFolder, caseSensitive: caseSensitive)
                .destinationPlan(volumeName: displayName(scanned))
        }
        var space: AnotherFolderSpace?
        if status.isReady, let chosenFolder {
            let needed = ChosenFolderTarget.destinationBytesNeeded(
                files: files.map { (url: $0.url, size: $0.size) }, chosen: chosenFolder, volumeID: volumeID
            )
            if needed > 0 {
                let keys = Set(files.map { snapshot($0.url).key })
                space = AnotherFolderSheetInfo.destinationSpace(
                    neededBytes: needed, destination: snapshot(chosenFolder), sourceDriveKeys: keys
                )
            }
        }
        return AnotherFolderSheetInfo.make(
            status: status,
            chosenFolder: chosenFolder,
            chosenFolderName: chosenFolder.map(displayName) ?? "",
            chosenDriveName: chosenFolder.map { snapshot($0).name } ?? "",
            plan: plan,
            destinationSpace: space
        )
    }
}
