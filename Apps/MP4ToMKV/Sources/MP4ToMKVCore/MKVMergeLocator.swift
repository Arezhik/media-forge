import Foundation

/// Finds `mkvmerge` and the FFmpeg tools used for subtitle handling.
/// Search order matches MKVForge: Apple silicon Homebrew, Intel Homebrew,
/// `/Applications/MKVToolNix*.app`, then PATH.
public enum MKVMergeLocator {
    public static let executableName = "mkvmerge"
    public static let fixedFolders = ["/opt/homebrew/bin", "/usr/local/bin"]
    public static let appBundlePrefix = "MKVToolNix"

    public static let missingMessage = "mkvmerge was not found. Looked in /opt/homebrew/bin, /usr/local/bin, /Applications/MKVToolNix*.app/Contents/MacOS and PATH."
    public static let missingFFprobeMessage = "ffprobe was not found in the app bundle or installed tools. Restore the bundled tools or install FFmpeg."
    public static let missingFFmpegMessage = "ffmpeg was not found in the app bundle or installed tools. Restore the bundled tools or install FFmpeg."

    public static func locateInstalled() -> String? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: "/Applications")) ?? []
        return locate(
            executableExists: { FileManager.default.isExecutableFile(atPath: $0) },
            applications: names,
            searchPath: ProcessInfo.processInfo.environment["PATH"] ?? ""
        )
    }

    public enum FFmpegToolLocator {
        public static let fixedFolders = ["/opt/homebrew/bin", "/usr/local/bin"]

        public static func locateBundledOrInstalled(_ executableName: String) -> String? {
            locate(
                executableName,
                bundledToolsDirectory: Bundle.main.resourceURL?.appendingPathComponent("Tools").path,
                executableExists: { FileManager.default.isExecutableFile(atPath: $0) },
                installedExecutable: { locateInstalled(executableName) }
            )
        }

        public static func locateInstalled(_ executableName: String) -> String? {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: "/Applications")) ?? []
            return locate(
                executableName,
                executableExists: { FileManager.default.isExecutableFile(atPath: $0) },
                applications: names,
                searchPath: ProcessInfo.processInfo.environment["PATH"] ?? ""
            )
        }

        public static func locate(
            _ executableName: String,
            bundledToolsDirectory: String?,
            executableExists: (String) -> Bool,
            installedExecutable: () -> String?
        ) -> String? {
            if let bundledToolsDirectory {
                let path = (bundledToolsDirectory as NSString).appendingPathComponent(executableName)
                if executableExists(path) { return path }
            }
            return installedExecutable()
        }

        public static func locate(
            _ executableName: String,
            executableExists: (String) -> Bool,
            applications: [String],
            searchPath: String
        ) -> String? {
            for folder in fixedFolders {
                let path = (folder as NSString).appendingPathComponent(executableName)
                if executableExists(path) { return path }
            }
            for name in applications {
                guard name.hasPrefix("FFmpeg"), (name as NSString).pathExtension.lowercased() == "app" else {
                    continue
                }
                let path = "/Applications/\(name)/Contents/MacOS/\(executableName)"
                if executableExists(path) { return path }
            }
            for directory in searchPath.split(separator: ":", omittingEmptySubsequences: true) {
                let path = (String(directory) as NSString).appendingPathComponent(executableName)
                if executableExists(path) { return path }
            }
            return nil
        }
    }

    public static func locate(
        executableExists: (String) -> Bool,
        applications: [String],
        searchPath: String
    ) -> String? {
        for folder in fixedFolders {
            let path = (folder as NSString).appendingPathComponent(executableName)
            if executableExists(path) { return path }
        }
        for name in applications {
            guard name.hasPrefix(appBundlePrefix), (name as NSString).pathExtension.lowercased() == "app" else {
                continue
            }
            let path = "/Applications/\(name)/Contents/MacOS/\(executableName)"
            if executableExists(path) { return path }
        }
        for directory in searchPath.split(separator: ":", omittingEmptySubsequences: true) {
            let path = (String(directory) as NSString).appendingPathComponent(executableName)
            if executableExists(path) { return path }
        }
        return nil
    }
}
