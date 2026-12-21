import Foundation

/// Bundled helper locations. The app looks in `Contents/Helpers` first, then
/// `MKVTEMPER_TOOLS_DIR` (the same layout `build-tools.sh` writes).
enum ToolPaths {
    static let validatorFileName = "mkvalidator"
    static let cleanFileName = "mkclean"
    static let mergeRelativePath = "MKVToolNix.app/Contents/MacOS/mkvmerge"

    static func mkvalidator(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        resolve(relativePath: validatorFileName, bundle: bundle, environment: environment)
    }

    static func mkclean(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        resolve(relativePath: cleanFileName, bundle: bundle, environment: environment)
    }

    static func mkvmerge(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        resolve(relativePath: mergeRelativePath, bundle: bundle, environment: environment)
    }

    static func resolve(
        relativePath: String,
        bundle: Bundle,
        environment: [String: String]
    ) -> URL? {
        if let helpers = helpersDirectory(in: bundle) {
            let bundled = appending(relativePath, to: helpers)
            if FileManager.default.fileExists(atPath: bundled.path) {
                return bundled
            }
        }
        let override = environment["MKVTEMPER_TOOLS_DIR"]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !override.isEmpty else { return nil }
        let fallback = appending(relativePath, to: URL(fileURLWithPath: override, isDirectory: true))
        guard FileManager.default.fileExists(atPath: fallback.path) else { return nil }
        return fallback
    }

    /// `MKVTemper.app/Contents/Helpers`.
    static func helpersDirectory(in bundle: Bundle) -> URL? {
        let helpers = bundle.bundleURL.appendingPathComponent("Contents/Helpers", isDirectory: true)
        guard FileManager.default.fileExists(atPath: helpers.path) else { return nil }
        return helpers
    }

    private static func appending(_ relativePath: String, to base: URL) -> URL {
        relativePath.split(separator: "/").reduce(base) { partial, part in
            partial.appendingPathComponent(String(part))
        }
    }
}
