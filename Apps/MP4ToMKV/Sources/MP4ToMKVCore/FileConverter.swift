import Foundation

public enum ConversionStatus: Equatable, Sendable {
    case converted(output: URL, backup: URL)
    case failed(String)
    case cancelled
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

    public static func temporarySubtitleURL(near final: URL) -> URL {
        let name = ".\(UUID().uuidString).mp4tomkv-c608.srt"
        return final.deletingLastPathComponent().appendingPathComponent(name)
    }

    public static func matchingSRTSidecars(for source: URL, manager: FileManager = .default) throws -> [URL] {
        let names = try manager.contentsOfDirectory(atPath: source.deletingLastPathComponent().path)
        let stem = source.deletingPathExtension().lastPathComponent.lowercased()
        return names
            .filter { name in
                let lowercased = name.lowercased()
                guard lowercased.hasSuffix(".srt") else { return false }
                let sidecarStem = String(lowercased.dropLast(4))
                return sidecarStem == stem || sidecarStem.hasPrefix(stem + ".")
            }
            .sorted()
            .map { source.deletingLastPathComponent().appendingPathComponent($0) }
            .filter { url in
                var isDirectory: ObjCBool = false
                return manager.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
            }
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
    private let locateTool: (String) -> String?
    private let usesDefaultRunner: Bool

    public init(
        run: ((String, [String]) throws -> ToolCommandResult)? = nil,
        manager: FileManager = .default,
        locateTool: @escaping (String) -> String? = { MKVMergeLocator.FFmpegToolLocator.locateBundledOrInstalled($0) }
    ) {
        self.run = run ?? { executable, arguments in
            try ToolCommand.run(executable: executable, arguments: arguments)
        }
        self.manager = manager
        self.locateTool = locateTool
        self.usesDefaultRunner = run == nil
    }

    public func convert(
        file: URL,
        sourceRoot: URL,
        backupRoot: URL,
        mkvmergePath: String,
        cancellation: ConversionCancellation? = nil
    ) -> ConversionStatus {
        if cancellation?.isCancelled == true { return .cancelled }
        let ext = file.pathExtension
        let isMovie = ext.compare("mp4", options: [.caseInsensitive]) == .orderedSame
            || ext.compare("m4v", options: [.caseInsensitive]) == .orderedSame
        guard isMovie else {
            return .failed("Only .mp4 and .m4v files are converted.")
        }

        let finalURL = ConversionPlacement.outputURL(for: file, fileExists: { manager.fileExists(atPath: $0) })
        let tempURL = ConversionPlacement.temporaryURL(near: finalURL)
        let subtitleSidecars: [URL]
        do {
            subtitleSidecars = try ConversionPlacement.matchingSRTSidecars(for: file, manager: manager)
        } catch {
            return .failed("Matching SRT sidecars could not be checked.")
        }

        let tracks: [C608SubtitleTrack]
        if let ffprobePath = locateTool("ffprobe") {
            do {
                let result = try runTool(
                    ffprobePath,
                    C608SubtitleProbe.arguments(inputPath: file.path),
                    cancellation: cancellation
                )
                if cancellation?.isCancelled == true { return .cancelled }
                guard result.status == 0 else {
                    return .failed("ffprobe exited with status \(result.status).")
                }
                tracks = try C608SubtitleProbe.tracks(from: result.standardOutput)
            } catch {
                if cancellation?.isCancelled == true { return .cancelled }
                return .failed("ffprobe could not inspect the file's subtitle tracks.")
            }
        } else {
            return .failed(MKVMergeLocator.missingFFprobeMessage)
        }

        let ffmpegPath: String?
        if tracks.isEmpty {
            ffmpegPath = nil
        } else {
            guard let path = locateTool("ffmpeg") else {
                return .failed(MKVMergeLocator.missingFFmpegMessage)
            }
            ffmpegPath = path
        }

        var temporarySubtitles: [URL] = []
        defer { temporarySubtitles.forEach(remove) }
        if let ffmpegPath {
            for track in tracks {
                let subtitleURL = ConversionPlacement.temporarySubtitleURL(near: finalURL)
                temporarySubtitles.append(subtitleURL)
                let extraction: ToolCommandResult
                do {
                    extraction = try runTool(
                        ffmpegPath,
                        C608SubtitleExtraction.arguments(
                            inputPath: file.path,
                            track: track,
                            outputPath: subtitleURL.path
                        ),
                        cancellation: cancellation
                    )
                } catch {
                    if cancellation?.isCancelled == true { return .cancelled }
                    return .failed("ffmpeg could not be started for c608 extraction.")
                }
                if cancellation?.isCancelled == true { return .cancelled }
                guard extraction.status == 0, (byteCount(subtitleURL) ?? 0) > 0 else {
                    return .failed("ffmpeg could not extract a c608 subtitle track.")
                }
            }
        }

        let extractedSubtitles = zip(temporarySubtitles, tracks).map { url, track in
            RemuxSubtitleInput(url: url, language: track.language, title: track.title)
        }
        let sidecarSubtitles = subtitleSidecars.map { url in
            RemuxSubtitleInput(url: url, language: sidecarLanguage(for: url, source: file))
        }
        let arguments: [String]
        do {
            arguments = try RemuxCommand.arguments(
                output: tempURL,
                input: file,
                subtitleInputs: sidecarSubtitles + extractedSubtitles
            )
        } catch {
            return .failed("mkvmerge needs absolute paths.")
        }

        let result: ToolCommandResult
        do {
            result = try runTool(mkvmergePath, arguments, cancellation: cancellation)
        } catch {
            remove(tempURL)
            if cancellation?.isCancelled == true { return .cancelled }
            return .failed("mkvmerge could not be started.")
        }

        if cancellation?.isCancelled == true {
            remove(tempURL)
            return .cancelled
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

        if cancellation?.isCancelled == true {
            try? manager.moveItem(at: backupURL, to: file)
            remove(tempURL)
            return .cancelled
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
        mkvmergePath: String,
        cancellation: ConversionCancellation? = nil
    ) -> [BatchFileResult] {
        var results: [BatchFileResult] = []
        for file in files {
            if cancellation?.isCancelled == true { break }
            results.append(
                BatchFileResult(
                    file: file,
                    status: convert(
                        file: file,
                        sourceRoot: sourceRoot,
                        backupRoot: backupRoot,
                        mkvmergePath: mkvmergePath,
                        cancellation: cancellation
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

    private func runTool(
        _ executable: String,
        _ arguments: [String],
        cancellation: ConversionCancellation?
    ) throws -> ToolCommandResult {
        if usesDefaultRunner {
            return try ToolCommand.run(executable: executable, arguments: arguments, cancellation: cancellation)
        }
        return try run(executable, arguments)
    }

    private func sidecarLanguage(for sidecar: URL, source: URL) -> String? {
        let sourceStem = source.deletingPathExtension().lastPathComponent.lowercased()
        let sidecarStem = sidecar.deletingPathExtension().lastPathComponent.lowercased()
        guard sidecarStem.hasPrefix(sourceStem + ".") else { return nil }
        let suffix = String(sidecarStem.dropFirst(sourceStem.count + 1)).split(separator: ".").first
        guard let suffix else { return nil }
        let language = String(suffix)
        guard language.count == 2 || language.count == 3,
              language.allSatisfy(\.isLetter) else {
            return nil
        }
        return language
    }
}
