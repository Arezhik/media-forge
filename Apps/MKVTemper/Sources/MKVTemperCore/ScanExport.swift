import Foundation

/// Schema v1 scan manifest helpers.
/// `rootPaths` is written when provided and omitted when nil, so older manifests still decode.
public enum ScanExport {
    public static let schemaVersion = 1

    public static func makeManifest(
        generatedAt: Date,
        toolVersions: [String: String],
        entries: [ScanManifestEntry],
        rootPaths: [String]? = nil
    ) -> ScanManifest {
        ScanManifest(
            schemaVersion: schemaVersion,
            generatedAt: generatedAt,
            toolVersions: toolVersions,
            entries: entries,
            rootPaths: rootPaths
        )
    }

    public static func makeEntry(
        path: String,
        fileSizeBytes: Int64,
        modifiedAt: Date,
        badge: ScanBadge,
        exitCode: Int,
        errorCodes: [String],
        warningCodes: [String],
        recommendedRoute: String
    ) -> ScanManifestEntry {
        ScanManifestEntry(
            path: path,
            fileSizeBytes: fileSizeBytes,
            modifiedAt: modifiedAt,
            status: badge.manifestStatus,
            exitCode: exitCode,
            errorCodes: errorCodes,
            warningCodes: warningCodes,
            recommendedRoute: recommendedRoute
        )
    }

    public static func exportJSON(_ manifest: ScanManifest) throws -> Data {
        try ScanManifest.encodeJSON(manifest)
    }

    public static func decodeJSON(_ data: Data) throws -> ScanManifest {
        try ScanManifest.decodeJSON(data)
    }

    public static func exportCSV(_ manifest: ScanManifest) -> String {
        ScanManifest.exportCSV(manifest)
    }

    /// Path shown in the results table. The longest matching root wins.
    /// A path that sits under none of the roots is returned unchanged.
    public static func relativeDisplayPath(for filePath: String, roots: [String]) -> String {
        let file = normalized(filePath)
        var bestRoot: String?
        for root in roots {
            let candidate = normalized(root)
            guard isWithin(file: file, root: candidate) else {
                continue
            }
            if let bestRoot, candidate.count <= bestRoot.count {
                continue
            }
            bestRoot = candidate
        }
        guard let bestRoot else {
            return filePath
        }
        if file == bestRoot {
            let name = (file as NSString).lastPathComponent
            return name.isEmpty ? file : name
        }
        if bestRoot == "/" {
            return String(file.dropFirst())
        }
        return String(file.dropFirst(bestRoot.count + 1))
    }

    private static func isWithin(file: String, root: String) -> Bool {
        if root.isEmpty {
            return false
        }
        if root == "/" {
            return file.hasPrefix("/")
        }
        if file == root {
            return true
        }
        return file.hasPrefix(root + "/")
    }

    private static func normalized(_ path: String) -> String {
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
