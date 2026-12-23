import Foundation

public enum ConversionStatus: Equatable, Sendable {
    case converted(output: URL, backup: URL)
    case failed(String)
}

public struct BatchFileResult: Equatable, Sendable {
    public var file: URL
    public var status: ConversionStatus

    public init(file: URL, status: ConversionStatus) {
        self.file = file
        self.status = status
    }
}

/// Names and paths for one conversion. The final MKV is never the file mkvmerge writes.
public enum ConversionPlacement {
    public static let collisionSuffix = "_to_mkv_converted.mkv"

    /// `<name>.mkv` beside the source, or `<original file name>_to_mkv_converted.mkv` when that MKV is already there.
    /// The collision name is not checked again. Callers do not pick a third name.
    public static func outputURL(for source: URL, fileExists: (String) -> Bool) -> URL {
        let preferred = source.deletingPathExtension().appendingPathExtension("mkv")
        if fileExists(preferred.path) {
            let name = source.lastPathComponent + collisionSuffix
            return source.deletingLastPathComponent().appendingPathComponent(name)
        }
        return preferred
    }

    /// Hidden temporary MKV in the destination folder. The `.mkv` suffix is required:
    /// mkvmerge chooses the container from the output extension.
    public static func temporaryURL(near final: URL) -> URL {
        let name = ".\(UUID().uuidString).mp4tomkv-tmp.mkv"
        return final.deletingLastPathComponent().appendingPathComponent(name)
    }

    /// Path of `file` relative to `root`, including the file name. Nil when `file` is outside `root`.
    public static func relativePath(of file: URL, under root: URL) -> String? {
        let rootPath = root.standardizedFileURL.path
        let filePath = file.standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard filePath.hasPrefix(prefix) else { return nil }
        let relative = String(filePath.dropFirst(prefix.count))
        if relative.isEmpty { return nil }
        return relative
    }

    public static func appending(relative: String, to root: URL) -> URL {
        var url = root
        for part in relative.split(separator: "/") {
            url = url.appendingPathComponent(String(part))
        }
        return url
    }
}

/// Remuxes one movie with mkvmerge, then moves the original into the backup folder.
public struct FileConverter {
    public var run: (String, [String]) throws -> ToolCommandResult
    private let manager: FileManager

    public init(
        run: @escaping (String, [String]) throws -> ToolCommandResult = ToolCommand.run,
        manager: FileManager = .default
    ) {
        self.run = run
        self.manager = manager
    }

    public func convert(file: URL, sourceRoot: URL, backupRoot: URL, mkvmergePath: String) -> ConversionStatus {
        let ext = file.pathExtension
        let isMovie = ext.compare("mp4", options: [.caseInsensitive]) == .orderedSame
            || ext.compare("m4v", options: [.caseInsensitive]) == .orderedSame
        guard isMovie else {
            return .failed("Only .mp4 and .m4v files are converted.")
        }

        let finalURL = ConversionPlacement.outputURL(for: file, fileExists: { manager.fileExists(atPath: $0) })
        let tempURL = ConversionPlacement.temporaryURL(near: finalURL)
        let arguments: [String]
        do {
            arguments = try RemuxCommand.arguments(output: tempURL, input: file)
        } catch {
            return .failed("mkvmerge needs an absolute path.")
        }

        let result: ToolCommandResult
        do {
            result = try run(mkvmergePath, arguments)
        } catch {
            remove(tempURL)
            return .failed("mkvmerge could not be started.")
        }

        let size = byteCount(tempURL)
        if !RemuxValidation.isAccepted(exitStatus: result.status, outputByteCount: size) {
            remove(tempURL)
            if result.status != 0 && result.status != 1 {
                return .failed("mkvmerge exited with status \(result.status).")
            }
            return .failed("The new MKV is missing or empty.")
        }

        guard let relative = ConversionPlacement.relativePath(of: file, under: sourceRoot) else {
            remove(tempURL)
            return .failed("The file is outside the source folder.")
        }
        let backupURL = ConversionPlacement.appending(relative: relative, to: backupRoot)
        do {
            try manager.createDirectory(
                at: backupURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try manager.moveItem(at: file, to: backupURL)
        } catch {
            remove(tempURL)
            return .failed("The original could not be moved to the backup folder.")
        }

        do {
            try manager.moveItem(at: tempURL, to: finalURL)
        } catch {
            try? manager.moveItem(at: backupURL, to: file)
            remove(tempURL)
            return .failed("The new MKV could not be moved into place.")
        }
        return .converted(output: finalURL, backup: backupURL)
    }

    /// One file at a time. A failed file does not stop the rest.
    public func convertAll(
        files: [URL],
        sourceRoot: URL,
        backupRoot: URL,
        mkvmergePath: String
    ) -> [BatchFileResult] {
        var results: [BatchFileResult] = []
        for file in files {
            results.append(
                BatchFileResult(
                    file: file,
                    status: convert(
                        file: file,
                        sourceRoot: sourceRoot,
                        backupRoot: backupRoot,
                        mkvmergePath: mkvmergePath
                    )
                )
            )
        }
        return results
    }

    private func byteCount(_ url: URL) -> Int64? {
        guard manager.fileExists(atPath: url.path) else { return nil }
        let attributes = try? manager.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }

    private func remove(_ url: URL) {
        guard manager.fileExists(atPath: url.path) else { return }
        try? manager.removeItem(at: url)
    }
}
