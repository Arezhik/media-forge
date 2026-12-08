import XCTest
@testable import RecastCore

final class FolderListerTests: XCTestCase {
    func testSkipsHiddenSubfolderSymlinkAndPackage() throws {
        let folder = try TemporaryFolder.make()
        defer { TemporaryFolder.remove(folder) }

        try TemporaryFolder.write("a.txt", in: folder, contents: "a")
        try TemporaryFolder.write("b.txt", in: folder, contents: "b")
        try TemporaryFolder.write(".hidden", in: folder, contents: "secret")

        let sub = folder.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try TemporaryFolder.write("inner.txt", in: sub, contents: "inner")

        let package = folder.appendingPathComponent("Clip.bundle", isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try TemporaryFolder.write("info", in: package, contents: "pkg")

        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("link.txt"),
            withDestinationURL: folder.appendingPathComponent("a.txt")
        )

        let names = try FolderLister.fileNames(in: folder)
        XCTAssertEqual(Set(names), ["a.txt", "b.txt"])
    }
}
