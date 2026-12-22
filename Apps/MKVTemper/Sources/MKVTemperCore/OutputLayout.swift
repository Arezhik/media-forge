import Foundation

public enum OutputMode: Equatable {
    case outputFolder(rootPath: String)
    case saveNextToOriginal
}

public enum OutputLayoutError: Error, Equatable {
    case destinationEqualsSource
    case outputAlreadyExists(path: String)
    case missingOutputFolder
}

public struct OutputDestination: Equatable {
    public let outputPath: String
    public let workDirectoryPath: String
    public let finalFilename: String

    public init(outputPath: String, workDirectoryPath: String, finalFilename: String) {
        self.outputPath = outputPath
        self.workDirectoryPath = workDirectoryPath
        self.finalFilename = finalFilename
    }
}

public enum OutputLayout {
    /// Places a repaired file in the output folder, keeping the scan-relative path and exact filename,
    /// or beside the source as `<stem>.repaired.mkv`. Refuses a destination that standardizes to the source.
    public static func resolve(
        sourcePath: String,
        mode: OutputMode,
        scanRoots: [String]
    ) throws -> OutputDestination {
        switch mode {
        case .outputFolder(let rootPath):
            if rootPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw OutputLayoutError.missingOutputFolder
            }
            let sourceStandard = standardized(sourcePath)
            let relative = ScanExport.relativeDisplayPath(for: sourcePath, roots: scanRoots)
            let outputPath = joined(directory: rootPath, relative: relative)
            if standardized(outputPath) == sourceStandard {
                throw OutputLayoutError.destinationEqualsSource
            }
            return OutputDestination(
                outputPath: outputPath,
                workDirectoryPath: parentDirectory(of: outputPath),
                finalFilename: (sourceStandard as NSString).lastPathComponent
            )
        case .saveNextToOriginal:
            let sourceStandard = standardized(sourcePath)
            let filename = (sourceStandard as NSString).lastPathComponent
            let stem = (filename as NSString).deletingPathExtension
            let finalFilename = stem + ".repaired.mkv"
            let workDirectoryPath = parentDirectory(of: sourceStandard)
            let outputPath = joined(directory: workDirectoryPath, relative: finalFilename)
            if standardized(outputPath) == sourceStandard {
                throw OutputLayoutError.destinationEqualsSource
            }
            return OutputDestination(
                outputPath: outputPath,
                workDirectoryPath: workDirectoryPath,
                finalFilename: finalFilename
            )
        }
    }

    public static func checkCollision(destinationPath: String, fileExists: (String) -> Bool) throws {
        if fileExists(destinationPath) {
            throw OutputLayoutError.outputAlreadyExists(path: destinationPath)
        }
    }

    private static func parentDirectory(of path: String) -> String {
        let standard = standardized(path)
        if standard == "/" || standard == "." {
            return standard
        }
        guard let slash = standard.lastIndex(of: "/") else {
            return "."
        }
        if slash == standard.startIndex {
            return "/"
        }
        return String(standard[..<slash])
    }

    private static func joined(directory: String, relative: String) -> String {
        let dir = standardized(directory)
        var rel = relative
        while rel.hasPrefix("/") {
            rel.removeFirst()
        }
        if rel.isEmpty || rel == "." {
            return dir
        }
        if dir == "/" {
            return standardized("/" + rel)
        }
        if dir == "." {
            return standardized(rel)
        }
        return standardized(dir + "/" + rel)
    }

    /// Lexical cleanup of `.`, `..`, and repeated separators. Does not touch the file system.
    private static func standardized(_ path: String) -> String {
        let isAbsolute = path.hasPrefix("/")
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        var stack: [String] = []
        for part in parts {
            if part == "." {
                continue
            }
            if part == ".." {
                if let last = stack.last, last != ".." {
                    stack.removeLast()
                } else if !isAbsolute {
                    stack.append("..")
                }
                continue
            }
            stack.append(String(part))
        }
        if isAbsolute {
            if stack.isEmpty {
                return "/"
            }
            return "/" + stack.joined(separator: "/")
        }
        if stack.isEmpty {
            return "."
        }
        return stack.joined(separator: "/")
    }
}
