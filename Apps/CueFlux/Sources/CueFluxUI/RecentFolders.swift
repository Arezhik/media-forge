import Foundation

/// Last five chosen folders, with security-scoped bookmark data when AppKit can make one.
public struct RecentFolder: Codable, Equatable, Identifiable, Sendable {
    public var path: String
    public var bookmark: Data?

    public init(path: String, bookmark: Data?) {
        self.path = path
        self.bookmark = bookmark
    }

    public var id: String { path }

    public var name: String {
        URL(fileURLWithPath: path).lastPathComponent
    }
}

enum RecentFolderStore {
    static let key = "recentFolders"
    static let limit = 5

    static func load(from defaults: UserDefaults) -> [RecentFolder] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([RecentFolder].self, from: data)) ?? []
    }

    static func save(_ folders: [RecentFolder], to defaults: UserDefaults) {
        let trimmed = Array(folders.prefix(limit))
        guard let data = try? JSONEncoder().encode(trimmed) else { return }
        defaults.set(data, forKey: key)
    }

    /// Moves `path` to the front. A nil bookmark keeps the one already stored.
    static func remembering(_ path: String, bookmark: Data?, in folders: [RecentFolder]) -> [RecentFolder] {
        let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
        let kept = bookmark ?? folders.first { $0.path == normalized }?.bookmark
        var next = folders.filter { $0.path != normalized }
        next.insert(RecentFolder(path: normalized, bookmark: kept), at: 0)
        return Array(next.prefix(limit))
    }
}
