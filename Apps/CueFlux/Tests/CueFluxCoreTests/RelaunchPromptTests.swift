import XCTest
@testable import CueFluxCore

final class RelaunchPromptTests: XCTestCase {
    private func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("relaunch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testTitlesAndTextPerExitKind() {
        XCTAssertEqual(RelaunchCopy.title(for: .crash), "CueFlux quit unexpectedly last time.")
        XCTAssertEqual(RelaunchCopy.title(for: .hang), "CueFlux stopped responding last time.")
        XCTAssertEqual(RelaunchCopy.title(for: .unknown), "CueFlux didn’t close normally last time.")
        XCTAssertEqual(
            RelaunchCopy.informative(for: .crash, filesAvailable: true),
            "It crashed. The debug log and diagnostic files from that session are ready to send. Nothing is sent unless you choose to."
        )
        XCTAssertEqual(
            RelaunchCopy.informative(for: .hang, filesAvailable: true),
            "It stopped responding for 20 seconds or more. The debug log and diagnostic files from that session are ready to send. Nothing is sent unless you choose to."
        )
        XCTAssertEqual(
            RelaunchCopy.informative(for: .unknown, filesAvailable: false),
            "It may have been force quit, or the Mac may have lost power or been shut down. The diagnostic files from that session are no longer available."
        )
    }

    func testButtonTitlesAndRecipient() {
        XCTAssertEqual(RelaunchCopy.emailTitle, "Email Log to Arezhik…")
        XCTAssertEqual(RelaunchCopy.exportTitle, "Export…")
        XCTAssertEqual(RelaunchCopy.notNowTitle, "Not Now")
        XCTAssertEqual(RelaunchCopy.crashReportsTitle, "Show macOS Crash Reports")
        XCTAssertEqual(RelaunchCopy.emailRecipient, "joshuabhtech@gmail.com")
    }

    func testZipNameUsesTheExportDate() {
        let date = Date(timeIntervalSince1970: 1_797_000_000)
        XCTAssertEqual(
            RelaunchCopy.zipFileName(on: date, timeZone: TimeZone(secondsFromGMT: 0)!),
            "CueFlux Diagnostics 2026-12-11.zip"
        )
    }

    func testFailureTextEndsReasonWithAPeriod() {
        XCTAssertEqual(
            RelaunchCopy.exportFailedText(file: "A.zip", folder: "Desktop", reason: "The disk is full"),
            "“A.zip” couldn’t be saved in “Desktop”. The disk is full. Try again, or choose another folder."
        )
        XCTAssertEqual(
            RelaunchCopy.exportFailedText(file: "A.zip", folder: "Desktop", reason: " "),
            "“A.zip” couldn’t be saved in “Desktop”. The file could not be written. Try again, or choose another folder."
        )
    }

    func testResolutionsClearMarkersOnlyWhenDone() {
        let clearing: [RelaunchResolution] = [.emailed, .exported, .notNow, .quit]
        let returning: [RelaunchResolution] = [.cancelled, .failed]
        XCTAssertTrue(clearing.allSatisfy { $0.clearsMarkers && !$0.showsPromptAgain })
        XCTAssertTrue(returning.allSatisfy { !$0.clearsMarkers && $0.showsPromptAgain })
    }

    func testBundleHoldsTheLogAndTheLeftoverFiles() throws {
        let dir = try tempDir()
        let crash = dir.appendingPathComponent("crash-breadcrumb.txt")
        let running = dir.appendingPathComponent("running.json")
        try Data("boom".utf8).write(to: crash)
        try Data("{}".utf8).write(to: running)
        let date = Date(timeIntervalSince1970: 0)
        let entries = DiagnosticsBundle.entries(debugLog: "line", previousRunFiles: [crash, running], date: date)
        XCTAssertEqual(entries.map(\.name), ["debug-log.txt", "crash-breadcrumb.txt", "running.json"])
        XCTAssertTrue(DiagnosticsBundle.entries(debugLog: "  \n", previousRunFiles: [], date: date).isEmpty)
        XCTAssertEqual(
            DiagnosticsBundle.entries(debugLog: "", previousRunFiles: [dir.appendingPathComponent("gone.txt")], date: date),
            []
        )
    }

    func testZipIsReadableAndHasTheRightChecksums() throws {
        XCTAssertEqual(ZipArchive.crc32(Data("123456789".utf8)), 0xCBF4_3926)
        let date = Date(timeIntervalSince1970: 1_797_000_000)
        let zip = ZipArchive.data(for: [
            ZipEntry(name: "a.txt", data: Data("hello".utf8), modified: date),
            ZipEntry(name: "b.txt", data: Data("world!".utf8), modified: date),
        ])
        let bytes = [UInt8](zip)
        XCTAssertEqual(Array(bytes[0..<4]), [0x50, 0x4B, 0x03, 0x04])
        let end = bytes.count - 22
        XCTAssertEqual(Array(bytes[end..<(end + 4)]), [0x50, 0x4B, 0x05, 0x06])
        XCTAssertEqual(Int(bytes[end + 10]) | (Int(bytes[end + 11]) << 8), 2)
        XCTAssertEqual(String(decoding: bytes[30..<35], as: UTF8.self), "a.txt")
        let dir = try tempDir()
        let file = dir.appendingPathComponent("test.zip")
        try zip.write(to: file)
        let unzip = "/usr/bin/unzip"
        if FileManager.default.isExecutableFile(atPath: unzip) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: unzip)
            process.arguments = ["-t", file.path]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0, output)
            XCTAssertTrue(output.contains("No errors detected"), output)
        }
    }

    func testUnresolvedPromptComesBackUntilItIsCleared() throws {
        let marker = CleanExitMarker(directory: try tempDir())
        let snapshot = RunStateSnapshot(
            launchID: "L", version: "1.5.0", build: "9", pid: 1,
            startedAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 1), state: "idle"
        )
        try marker.begin(snapshot)
        XCTAssertEqual(CleanExitMarker(directory: marker.directory).collectPreviousRun()?.kind, .unknown)
        let again = try XCTUnwrap(CleanExitMarker(directory: marker.directory).collectPreviousRun())
        XCTAssertEqual(again.kind, .unknown)
        XCTAssertEqual(again.lastSnapshot?.state, "idle")
        marker.clearPreviousRun()
        XCTAssertNil(CleanExitMarker(directory: marker.directory).collectPreviousRun())
    }
}
