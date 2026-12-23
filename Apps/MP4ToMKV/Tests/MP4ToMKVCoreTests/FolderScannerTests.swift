import XCTest
@testable import MP4ToMKVCore

final class FolderScannerTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("mp4tomkv-scan-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root {
            try? FileManager.default.removeItem(at: root)
        }
    }

    func testScanIncludesChildFolders() throws {
        try touch("Movie.mp4")
        try touch("Season/Episode.m4v")
        try touch("Season/Disc/Extra.MP4")

        let files = try FolderScanner().scan(folder: root)
        XCTAssertEqual(files.map(\.name).sorted(), ["Episode.m4v", "Extra.MP4", "Movie.mp4"])
        let episode = try XCTUnwrap(files.first { $0.name == "Episode.m4v" })
        XCTAssertEqual(episode.relativeFolder, "Season")
        let extra = try XCTUnwrap(files.first { $0.name == "Extra.MP4" })
        XCTAssertEqual(extra.relativeFolder, "Season/Disc")
        let movie = try XCTUnwrap(files.first { $0.name == "Movie.mp4" })
        XCTAssertEqual(movie.relativeFolder, "")
    }

    func testScanKeepsOnlyMP4AndM4V() throws {
        try touch("Movie.mp4")
        try touch("Clip.m4v")
        try touch("UPPER.MP4")
        try touch("Show.M4V")
        try touch("Already.mkv")
        try touch("notes.txt")
        try touch(".hidden/secret.mp4")
        try touch(".secret.mp4")
        try touch("Player.app/Contents/inside.mp4")
        try touch("Originals/kept.mp4")

        let names = try FolderScanner().scan(folder: root).map(\.name).sorted()
        XCTAssertEqual(names, ["Clip.m4v", "Movie.mp4", "Show.M4V", "UPPER.MP4", "kept.mp4"])
    }

    private func touch(_ relative: String) throws {
        var url = root!
        for part in relative.split(separator: "/") {
            url = url.appendingPathComponent(String(part))
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0x00]).write(to: url)
    }
}
