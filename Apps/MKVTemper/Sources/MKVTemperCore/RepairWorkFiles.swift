import Foundation

/// ASCII temp aliases and owned work-file names for mkclean, mkvalidator, and mkvmerge.
public enum RepairWorkFiles {
    public static let prefix = ".mkvtemper-"

    public static func needsAlias(forPath path: String) -> Bool {
        containsNonASCII(path)
    }

    public static func needsAlias(forFilename name: String) -> Bool {
        containsNonASCII(name)
    }

    public static func isOwnedWorkFile(_ filename: String) -> Bool {
        filename.hasPrefix(prefix) && filename.hasSuffix(".mkv")
    }

    public struct WorkSet: Equatable {
        public let id: String
        public let inputAliasName: String
        public let intermediateName: String
        public let tempOutputName: String

        public init(id: String) {
            self.id = id
            self.inputAliasName = "\(RepairWorkFiles.prefix)\(id).in.mkv"
            self.intermediateName = "\(RepairWorkFiles.prefix)\(id).merge.mkv"
            self.tempOutputName = "\(RepairWorkFiles.prefix)\(id).tmp.mkv"
        }
    }

    public static func staleWorkFiles(in filenames: [String]) -> [String] {
        filenames.filter(isOwnedWorkFile)
    }

    public static func validatorArguments(forFilename relativeOrPath: String) -> [String] {
        ValidatorArguments.build(inputPath: relativeOrPath)
    }

    private static func containsNonASCII(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            scalar.value > 0x7F
        }
    }
}
