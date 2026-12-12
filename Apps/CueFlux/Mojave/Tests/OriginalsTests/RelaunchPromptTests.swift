import Foundation
import XCTest
@testable import CueFluxMojaveCore

final class RelaunchPromptTests: XCTestCase {
    private var folder: URL?

    override func setUp() {
        super.setUp()
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("RelaunchPromptTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        folder = root
    }

    override func tearDown() {
        if let folder {
            try? FileManager.default.removeItem(at: folder)
        }
        folder = nil
        super.tearDown()
    }

    func testTitlesForEachExit() {
        XCTAssertEqual(RelaunchCopy.title(for: .crashed), "CueFlux quit unexpectedly last time.")
        XCTAssertEqual(RelaunchCopy.title(for: .hung), "CueFlux stopped responding last time.")
        XCTAssertEqual(RelaunchCopy.title(for: .unexplained), "CueFlux didn’t close normally last time.")
    }

    func testInformativeTextWithAndWithoutFiles() {
        let ready = " The debug log and diagnostic files from that session are ready to send. Nothing is sent unless you choose to."
        let missing = " The diagnostic files from that session are no longer available."
        XCTAssertEqual(
            RelaunchCopy.informative(for: .crashed, filesAvailable: true),
            "It crashed." + ready
        )
        XCTAssertEqual(
            RelaunchCopy.informative(for: .crashed, filesAvailable: false),
            "It crashed." + missing
        )
        XCTAssertEqual(
            RelaunchCopy.informative(for: .hung, filesAvailable: true),
            "It stopped responding for 20 seconds or more." + ready
        )
        XCTAssertEqual(
            RelaunchCopy.informative(for: .hung, filesAvailable: false),
            "It stopped responding for 20 seconds or more." + missing
        )
        XCTAssertEqual(
            RelaunchCopy.informative(for: .unexplained, filesAvailable: true),
            "It may have been force quit, or the Mac may have lost power or been shut down." + ready
        )
        XCTAssertEqual(
            RelaunchCopy.informative(for: .unexplained, filesAvailable: false),
            "It may have been force quit, or the Mac may have lost power or been shut down." + missing
        )
    }

    func testExportFailedText() {
        XCTAssertEqual(
            RelaunchCopy.exportFailedText(file: "CueFlux Diagnostics 2024-03-15.zip", folder: "Desktop", reason: ""),
            "“CueFlux Diagnostics 2024-03-15.zip” couldn’t be saved in “Desktop”. The file could not be written. Try again, or choose another folder."
        )
        XCTAssertEqual(
            RelaunchCopy.exportFailedText(file: "log.zip", folder: "Documents", reason: "Permission denied"),
            "“log.zip” couldn’t be saved in “Documents”. Permission denied. Try again, or choose another folder."
        )
        XCTAssertEqual(
            RelaunchCopy.exportFailedText(file: "log.zip", folder: "Documents", reason: "Disk full."),
            "“log.zip” couldn’t be saved in “Documents”. Disk full. Try again, or choose another folder."
        )
    }

    func testZipFileNameUsesFixedUTCDay() {
        let date = Date(timeIntervalSince1970: 1_710_504_000)
        let utc = TimeZone(secondsFromGMT: 0)
        XCTAssertNotNil(utc)
        XCTAssertEqual(
            RelaunchCopy.zipFileName(on: date, timeZone: utc ?? TimeZone(identifier: "UTC")!),
            "CueFlux Diagnostics 2024-03-15.zip"
        )
    }

    func testResolutionFlags() {
        let clearing: [RelaunchResolution] = [.emailed, .exported, .notNow, .quit]
        let again: [RelaunchResolution] = [.cancelled, .failed]
        XCTAssertEqual(clearing.count + again.count, 6)
        for item in clearing {
            XCTAssertTrue(item.clearsMarkers, "\(item)")
            XCTAssertFalse(item.showsPromptAgain, "\(item)")
        }
        for item in again {
            XCTAssertFalse(item.clearsMarkers, "\(item)")
            XCTAssertTrue(item.showsPromptAgain, "\(item)")
        }
    }

    func testDiagnosticsBundleOrdersLogThenFileNames() throws {
        let root = try temporaryFolder()
        let zeta = root.appendingPathComponent("zeta.txt")
        let alpha = root.appendingPathComponent("alpha.txt")
        let missing = root.appendingPathComponent("missing.txt")
        try Data("z".utf8).write(to: zeta)
        try Data("a".utf8).write(to: alpha)
        let date = Date(timeIntervalSince1970: 1_710_504_000)
        let entries = DiagnosticsBundle.entries(
            debugLog: "session log",
            previousRunFiles: [zeta, missing, alpha],
            date: date
        )
        XCTAssertEqual(entries.map { $0.name }, [DiagnosticsBundle.debugLogName, "alpha.txt", "zeta.txt"])
        XCTAssertEqual(entries.map { $0.data }, [Data("session log".utf8), Data("a".utf8), Data("z".utf8)])
        XCTAssertEqual(entries.map { $0.modified }, [date, date, date])
    }

    func testDiagnosticsBundleEmptyWhenNothingCanBeSent() throws {
        let root = try temporaryFolder()
        let missing = root.appendingPathComponent("gone.txt")
        XCTAssertEqual(
            DiagnosticsBundle.entries(debugLog: " \n\t", previousRunFiles: [missing], date: Date(timeIntervalSince1970: 0)),
            []
        )
        XCTAssertEqual(
            DiagnosticsBundle.entries(debugLog: "", previousRunFiles: [], date: Date(timeIntervalSince1970: 0)),
            []
        )
    }

    func testZipArchiveSignaturesCRCAndEntryCount() {
        XCTAssertEqual(ZipArchive.crc32(Data("123456789".utf8)), 0xCBF43926)
        let modified = Date(timeIntervalSince1970: 0)
        let entries = [
            ZipEntry(name: "a.txt", data: Data("123456789".utf8), modified: modified),
            ZipEntry(name: "b.txt", data: Data("hi".utf8), modified: modified),
        ]
        let bytes = [UInt8](ZipArchive.data(for: entries))
        XCTAssertTrue(bytes.contains(sequence: [0x50, 0x4B, 0x03, 0x04]))
        XCTAssertTrue(bytes.contains(sequence: [0x50, 0x4B, 0x01, 0x02]))
        XCTAssertTrue(bytes.contains(sequence: [0x50, 0x4B, 0x05, 0x06]))
        XCTAssertGreaterThanOrEqual(bytes.count, 22)
        let onDisk = Int(UInt16(bytes[bytes.count - 14]) | (UInt16(bytes[bytes.count - 13]) << 8))
        let total = Int(UInt16(bytes[bytes.count - 12]) | (UInt16(bytes[bytes.count - 11]) << 8))
        XCTAssertEqual(onDisk, entries.count)
        XCTAssertEqual(total, entries.count)
    }

    func testUnresolvedHangComesBackUntilCleared() throws {
        let paths = DiagnosticsPaths(folder: try temporaryFolder())
        try Data("hang".utf8).write(to: paths.hang)

        let moved = ExitMarker.takeReport(paths)
        XCTAssertEqual(moved?.exit, .hung)
        XCTAssertEqual(moved?.attachments.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.hang.path))

        let again = ExitMarker.takeReport(paths)
        XCTAssertEqual(again?.exit, .hung)
        XCTAssertEqual(again?.attachments.count, 1)
        XCTAssertEqual(again?.attachments.first?.lastPathComponent, "hang-marker.txt")
        XCTAssertEqual(again?.exit, ExitMarker.unresolvedReport(paths)?.exit)
        XCTAssertEqual(again?.attachments, ExitMarker.unresolvedReport(paths)?.attachments)

        ExitMarker.clearLastRun(paths)
        XCTAssertNil(ExitMarker.takeReport(paths))
        XCTAssertNil(ExitMarker.unresolvedReport(paths))
    }

    func testCrashMarkerLeftBehindWinsOverHang() throws {
        let paths = DiagnosticsPaths(folder: try temporaryFolder())
        try FileManager.default.createDirectory(at: paths.lastRun, withIntermediateDirectories: true)
        try Data("crash".utf8).write(to: paths.lastRun.appendingPathComponent("crash-breadcrumb.txt"))
        try Data("hang".utf8).write(to: paths.lastRun.appendingPathComponent("hang-marker.txt"))

        let left = ExitMarker.unresolvedReport(paths)
        XCTAssertEqual(left?.exit, .crashed)
        XCTAssertEqual(left?.attachments.map { $0.lastPathComponent }, ["crash-breadcrumb.txt", "hang-marker.txt"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.lastRun.appendingPathComponent("hang-marker.txt").path))

        try Data("crash".utf8).write(to: paths.crash)
        try Data("hang".utf8).write(to: paths.hang)
        XCTAssertEqual(ExitMarker.takeReport(paths)?.exit, .crashed)
    }

    private func temporaryFolder() throws -> URL {
        guard let folder else {
            XCTFail("Missing temporary folder")
            throw CocoaError(.fileNoSuchFile)
        }
        return folder
    }
}

private extension Array where Element == UInt8 {
    func contains(sequence needle: [UInt8]) -> Bool {
        guard !needle.isEmpty, needle.count <= count else { return false }
        let last = count - needle.count
        for index in 0...last {
            if Array(self[index..<(index + needle.count)]) == needle {
                return true
            }
        }
        return false
    }
}
