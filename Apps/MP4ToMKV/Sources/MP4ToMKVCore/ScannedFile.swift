import Foundation

/// One `.mp4` or `.m4v` found under the source folder.
public struct ScannedFile: Equatable, Sendable {
    public var url: URL
    public var name: String
    /// Directory of `url` relative to the source folder. Empty when the file sits in the source folder itself.
    public var relativeFolder: String

    public init(url: URL, name: String, relativeFolder: String) {
        self.url = url
        self.name = name
        self.relativeFolder = relativeFolder
    }
}
