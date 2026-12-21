import Foundation
import XCTest
@testable import MKVTemperCore

final class ReadOnlyFileIntegrityTests: XCTestCase {
    func testSHA256MatchesKnownVectors() {
        XCTAssertEqual(
            ReadOnlyFileCheck.sha256Hex(of: Data()),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
        XCTAssertEqual(
            ReadOnlyFileCheck.sha256Hex(of: Data("abc".utf8)),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
        XCTAssertEqual(
            ReadOnlyFileCheck.sha256Hex(
                of: Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)
            ),
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
        )
    }

    func testReadingAttributesAndSHA256LeavesSizeMtimeAndBytesUnchanged() throws {
        let fileManager = FileManager.default
        let url = fileManager.temporaryDirectory
            .appendingPathComponent("mkvtemper-readonly-\(UUID().uuidString).mkv")
        var payload = Data([0x1A, 0x45, 0xDF, 0xA3, 0x00, 0xFF])
        payload.append(Data("MKVTemper read-only 映画".utf8))
        try payload.write(to: url)
        defer { try? fileManager.removeItem(at: url) }

        let beforeAttributes = try fileManager.attributesOfItem(atPath: url.path)
        let beforeSize = try XCTUnwrap(int64Value(beforeAttributes[.size]))
        let beforeModified = try XCTUnwrap(beforeAttributes[.modificationDate] as? Date)
        let beforeBytes = try Data(contentsOf: url)

        let snapshot = try ReadOnlyFileCheck.capture(atPath: url.path)

        let afterAttributes = try fileManager.attributesOfItem(atPath: url.path)
        let afterSize = try XCTUnwrap(int64Value(afterAttributes[.size]))
        let afterModified = try XCTUnwrap(afterAttributes[.modificationDate] as? Date)
        let afterBytes = try Data(contentsOf: url)

        XCTAssertEqual(afterSize, beforeSize)
        XCTAssertEqual(afterModified, beforeModified)
        XCTAssertEqual(afterBytes, beforeBytes)
        XCTAssertEqual(afterBytes, payload)
        XCTAssertEqual(snapshot.fileSizeBytes, beforeSize)
        XCTAssertEqual(snapshot.modifiedAt, beforeModified)
        XCTAssertEqual(snapshot.sha256Hex, ReadOnlyFileCheck.sha256Hex(of: beforeBytes))
    }

    func testCaptureDoesNotCreateAMissingFile() {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkvtemper-missing-\(UUID().uuidString).mkv")
            .path
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
        XCTAssertThrowsError(try ReadOnlyFileCheck.capture(atPath: path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }

    private func int64Value(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber {
            return number.int64Value
        }
        if let number = value as? Int64 {
            return number
        }
        if let number = value as? Int {
            return Int64(number)
        }
        if let number = value as? UInt64 {
            return Int64(number)
        }
        return nil
    }
}
