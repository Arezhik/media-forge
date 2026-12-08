import Foundation

/// Top-level regular files in a folder. Skips dot-names, subfolders, symlinks, and packages.
public enum FolderLister {
    public static func fileNames(in folder: URL) throws -> [String] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: Array(keys),
            options: []
        )
        var names: [String] = []
        names.reserveCapacity(urls.count)
        for url in urls {
            let name = url.lastPathComponent
            if name.hasPrefix(".") { continue }
            let values = try url.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true { continue }
            if values.isRegularFile != true { continue }
            // Resource values can describe the symlink target. `attributesOfItem`
            // does not follow the link, so a symlink to a regular file stays out.
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let fileType = attributes[.type] as? FileAttributeType
            if fileType == .typeSymbolicLink || fileType != .typeRegular { continue }
            names.append(name)
        }
        return names
    }
}
