import Foundation
import XCTest
@testable import MKVTemperCore

final class ScanExportTests: XCTestCase {
    func testSchemaV1JSONRoundTripOmitsRootPaths() throws {
        let generatedAt = try date("2026-03-01T08:30:00Z")
        let modifiedAt = try date("2026-03-01T08:15:00Z")
        let manifest = ScanExport.makeManifest(
            generatedAt: generatedAt,
            toolVersions: ["mkvalidator": "d697611", "mkclean": "0.9.0"],
            entries: [
                ScanExport.makeEntry(
                    path: "/library/movie.mkv",
                    fileSizeBytes: 4096,
                    modifiedAt: modifiedAt,
                    badge: .errors,
                    exitCode: 0,
                    errorCodes: ["ERR005"],
                    warningCodes: ["WRN801"],
                    recommendedRoute: "mkclean"
                )
            ]
        )

        let data = try ScanExport.exportJSON(manifest)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("rootPaths"))
        XCTAssertTrue(text.hasSuffix("\n"))

        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(
            Set(object.keys),
            ["entries", "generatedAt", "schemaVersion", "toolVersions"]
        )
        XCTAssertEqual(object["schemaVersion"] as? Int, 1)
        XCTAssertEqual(manifest.schemaVersion, ScanExport.schemaVersion)

        let decoded = try ScanExport.decodeJSON(data)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded, manifest)
        XCTAssertEqual(decoded.entries.first?.status, ScanBadge.errors.manifestStatus)
        XCTAssertEqual(decoded.entries.first?.errorCodes, ["ERR005"])
        XCTAssertEqual(decoded.entries.first?.fileSizeBytes, 4096)
    }

    func testCSVExportColumnsAndRows() throws {
        let generatedAt = try date("2026-03-01T08:30:00Z")
        let modifiedAt = try date("2026-03-01T08:15:00Z")
        let manifest = ScanExport.makeManifest(
            generatedAt: generatedAt,
            toolVersions: ["mkvalidator": "d697611"],
            entries: [
                ScanExport.makeEntry(
                    path: "movie.mkv",
                    fileSizeBytes: 4096,
                    modifiedAt: modifiedAt,
                    badge: .valid,
                    exitCode: 0,
                    errorCodes: [],
                    warningCodes: [],
                    recommendedRoute: "ignore"
                ),
                ScanExport.makeEntry(
                    path: "dir,odd.mkv",
                    fileSizeBytes: 12,
                    modifiedAt: modifiedAt,
                    badge: .warnings,
                    exitCode: 0,
                    errorCodes: [],
                    warningCodes: ["WRN801", "WRN307"],
                    recommendedRoute: "mkclean"
                ),
            ]
        )

        let csv = ScanExport.exportCSV(manifest)
        XCTAssertEqual(csv, ScanManifest.exportCSV(manifest))
        let rows = csv.components(separatedBy: "\r\n")
        XCTAssertEqual(
            rows,
            [
                "path,fileSizeBytes,modifiedAt,status,exitCode,errorCodes,warningCodes,recommendedRoute",
                "movie.mkv,4096,2026-03-01T08:15:00Z,valid,0,,,ignore",
                "\"dir,odd.mkv\",12,2026-03-01T08:15:00Z,warnings,0,,WRN801;WRN307,mkclean",
                "",
            ]
        )
    }

    func testSchemaV1WritesRootPathsWhenProvided() throws {
        let generatedAt = try date("2026-03-01T08:30:00Z")
        let roots = ["/library", "/vault/a"]
        let manifest = ScanExport.makeManifest(
            generatedAt: generatedAt,
            toolVersions: ["mkvalidator": "d697611"],
            entries: [],
            rootPaths: roots
        )

        let data = try ScanExport.exportJSON(manifest)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("rootPaths"))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["rootPaths"] as? [String], roots)
        XCTAssertEqual(
            Set(object.keys),
            ["entries", "generatedAt", "rootPaths", "schemaVersion", "toolVersions"]
        )

        let decoded = try ScanExport.decodeJSON(data)
        XCTAssertEqual(decoded.rootPaths, roots)
        XCTAssertEqual(decoded, manifest)
    }

    func testDecodeManifestWithoutRootPaths() throws {
        let legacy = """
        {
          "entries": [],
          "generatedAt": "2026-03-01T08:30:00Z",
          "schemaVersion": 1,
          "toolVersions": {"mkvalidator": "d697611"}
        }
        """
        let decoded = try ScanExport.decodeJSON(Data(legacy.utf8))
        XCTAssertNil(decoded.rootPaths)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertTrue(decoded.entries.isEmpty)
        XCTAssertEqual(decoded.toolVersions, ["mkvalidator": "d697611"])
        XCTAssertEqual(decoded.generatedAt, try date("2026-03-01T08:30:00Z"))
    }

    func testRelativeDisplayPathSingleRootMultipleRootsAndFallback() {
        XCTAssertEqual(
            ScanExport.relativeDisplayPath(
                for: "/library/Season 01/Episode 02.mkv",
                roots: ["/library"]
            ),
            "Season 01/Episode 02.mkv"
        )
        XCTAssertEqual(
            ScanExport.relativeDisplayPath(
                for: "/library/Season 01/映画.mkv",
                roots: ["/library/"]
            ),
            "Season 01/映画.mkv"
        )

        let roots = ["/vault/a", "/vault/a/nested", "/other"]
        XCTAssertEqual(
            ScanExport.relativeDisplayPath(for: "/vault/a/nested/film.mkv", roots: roots),
            "film.mkv"
        )
        XCTAssertEqual(
            ScanExport.relativeDisplayPath(for: "/vault/a/movie.mkv", roots: roots),
            "movie.mkv"
        )
        XCTAssertEqual(
            ScanExport.relativeDisplayPath(for: "/other/loose file.mkv", roots: roots),
            "loose file.mkv"
        )

        XCTAssertEqual(
            ScanExport.relativeDisplayPath(for: "/tmp/loose.mkv", roots: ["/library", "/other"]),
            "/tmp/loose.mkv"
        )
        XCTAssertEqual(
            ScanExport.relativeDisplayPath(for: "/tmp/loose.mkv", roots: []),
            "/tmp/loose.mkv"
        )
        XCTAssertEqual(
            ScanExport.relativeDisplayPath(for: "/library-extra/a.mkv", roots: ["/library"]),
            "/library-extra/a.mkv"
        )
    }

    private func date(_ iso: String) throws -> Date {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return try XCTUnwrap(formatter.date(from: iso))
    }
}
