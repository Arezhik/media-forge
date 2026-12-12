import Foundation

/// Row value, caption and red note for a sheet that cannot run with "Another folder".
public struct AnotherFolderBlockedCopy: Equatable, Sendable {
    public let value: String
    /// Nil: the view shows the saved path instead.
    public let caption: String?
    /// "Choose…" or "Change…".
    public let actionTitle: String
    /// Markdown. The first sentence is bold.
    public let note: String

    public init(value: String, caption: String?, actionTitle: String, note: String) {
        self.value = value
        self.caption = caption
        self.actionTitle = actionTitle
        self.note = note
    }
}

public struct AnotherFolderRefusalAlert: Equatable, Sendable {
    public let title: String
    public let message: String

    public init(title: String, message: String) {
        self.title = title
        self.message = message
    }
}

public struct AnotherFolderSpaceCopy: Equatable, Sendable {
    public let title: String
    public let caption: String
    /// Markdown red note, only when there is not enough room.
    public let redNote: String?

    public init(title: String, caption: String, redNote: String?) {
        self.title = title
        self.caption = caption
        self.redNote = redNote
    }
}

/// Wording for the "Another folder" option. The views only show these strings.
public enum AnotherFolderCopy {
    public static let radioCaption = "Originals move to the folder below, inside a folder named for the scanned folder, with their subfolders kept. The optimized file takes the original’s name and place."
    public static let noFolderText = "No folder chosen"
    public static let choose = "Choose…"
    public static let change = "Change…"
    public static let chooserMessage = "Choose where originals go. They keep the scanned folder’s name and subfolders."
    public static let chooserPrompt = "Choose"
    public static let chooseAnotherFolder = "Choose Another Folder…"
    public static let subfoldersKept = "Subfolders are kept. Set in Settings."
    public static let setInSettings = "Set in Settings."

    public static func settingsNote(status: ChosenFolderStatus, scannedName: String) -> String? {
        switch status {
        case .ready:
            return nil
        case .noFolder:
            return "No folder chosen. Choose one before optimizing."
        case let .unavailable(name):
            return "“\(name)” isn’t available. Connect the drive or choose another folder."
        case .inside:
            return "This folder is inside “\(scannedName)”, the scanned folder. Choose a folder outside it."
        case .isScanned:
            return "This folder is the scanned folder. Choose a different folder."
        case .parentOfScanned:
            return "Originals would go into “\(scannedName)” itself. Choose a different folder."
        case let .notWritable(name):
            return "“\(name)” can’t be written to. Choose another folder."
        }
    }

    public static func refusalAlert(
        _ refusal: ChosenFolderRefusal,
        chosenName: String,
        scannedName: String
    ) -> AnotherFolderRefusalAlert {
        switch refusal {
        case .inside:
            return AnotherFolderRefusalAlert(
                title: "Originals can’t go inside the scanned folder",
                message: "“\(chosenName)” is inside “\(scannedName)”, the folder CueFlux is scanning, so originals there could be scanned again. Choose a folder outside “\(scannedName)”, such as one on another drive."
            )
        case .isScanned:
            return AnotherFolderRefusalAlert(
                title: "Originals can’t go inside the scanned folder",
                message: "“\(scannedName)” is the folder CueFlux is scanning, so originals there could be scanned again. Choose a folder outside “\(scannedName)”, such as one on another drive."
            )
        case .parentOfScanned:
            return AnotherFolderRefusalAlert(
                title: "Originals would land in the scanned folder",
                message: "Originals keep the scanned folder’s name, so choosing “\(chosenName)” would put them in “\(scannedName)” itself, next to the optimized files. Choose a different folder."
            )
        }
    }

    /// Nil when the status is ready.
    public static func blocked(
        status: ChosenFolderStatus,
        chosenFolderName: String,
        scannedName: String
    ) -> AnotherFolderBlockedCopy? {
        let tail = " No files were changed."
        switch status {
        case .ready:
            return nil
        case .noFolder:
            return AnotherFolderBlockedCopy(
                value: noFolderText,
                caption: "Originals need a destination.",
                actionTitle: choose,
                note: "**No folder is chosen for originals.** Choose one in Settings, or select a different Originals option." + tail
            )
        case let .unavailable(name):
            return AnotherFolderBlockedCopy(
                value: "Folder not available",
                caption: nil,
                actionTitle: change,
                note: "**“\(name)” isn’t available.** Connect the drive or choose another folder for originals." + tail
            )
        case .inside:
            return AnotherFolderBlockedCopy(
                value: "Folder not allowed",
                caption: nil,
                actionTitle: change,
                note: "**“\(chosenFolderName)” is inside the scanned folder.** Originals can’t go there, because they could be scanned again. Choose a folder outside “\(scannedName)”." + tail
            )
        case .isScanned:
            return AnotherFolderBlockedCopy(
                value: "Folder not allowed",
                caption: nil,
                actionTitle: change,
                note: "**“\(scannedName)” is the scanned folder.** Originals can’t go there, because they could be scanned again. Choose a different folder." + tail
            )
        case .parentOfScanned:
            return AnotherFolderBlockedCopy(
                value: "Folder not allowed",
                caption: nil,
                actionTitle: change,
                note: "**Originals would land in “\(scannedName)” itself.** They keep the scanned folder’s name, so they would sit next to the optimized files. Choose a different folder." + tail
            )
        case let .notWritable(name):
            return AnotherFolderBlockedCopy(
                value: "Folder not writable",
                caption: nil,
                actionTitle: change,
                note: "**“\(name)” can’t be written to.** Check its permissions or choose another folder for originals." + tail
            )
        }
    }

    public static func rowValue(chosenFolderName: String, chosenDriveName: String) -> String {
        "Moved to “\(chosenFolderName)” on “\(chosenDriveName)”"
    }

    public static func space(
        _ space: AnotherFolderSpace,
        aboutNeeded: String,
        free: String,
        shortfall: String
    ) -> AnotherFolderSpaceCopy {
        if space.enough {
            return AnotherFolderSpaceCopy(
                title: "About \(aboutNeeded) on “\(space.name)”",
                caption: "Room for every original that moves there. \(free) free.",
                redNote: nil
            )
        }
        return AnotherFolderSpaceCopy(
            title: "Not enough space",
            caption: "About \(aboutNeeded) needed on “\(space.name)”. \(free) free.",
            redNote: "Free up about \(shortfall) on “\(space.name)”, or check fewer or smaller files."
        )
    }
}
