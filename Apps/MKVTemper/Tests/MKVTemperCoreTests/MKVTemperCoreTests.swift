import Foundation
import XCTest
@testable import MKVTemperCore

final class MKVTemperCoreTests: XCTestCase {
    func testCatalogLoadsPinnedCommit() throws {
        let catalog = try DiagnosticCatalog.load()
        XCTAssertEqual(catalog.schemaVersion, 1)
        XCTAssertEqual(catalog.mkvalidatorCommit, "289c47e")
        XCTAssertEqual(catalog.upstreamBaseline, "d697611")
        XCTAssertGreaterThan(catalog.allEntries.count, 0)
        XCTAssertEqual(catalog.entry(for: "ERR003")?.route, .manual)
        XCTAssertEqual(catalog.entry(for: "WRN0C0")?.route, .mkvmergeThenMkclean)
        XCTAssertEqual(catalog.entry(for: "WRN801")?.route, .mkclean)
        let codes = catalog.allEntries.map(\.code)
        XCTAssertEqual(codes, codes.sorted())
        XCTAssertEqual(Set(codes).count, codes.count)
    }

    func testDiagnosticCatalogFixtureDecodesEveryRoute() throws {
        let catalog = try DiagnosticCatalog.load(from: Data(Fixtures.catalogJSON.utf8))
        XCTAssertEqual(catalog.schemaVersion, 2)
        XCTAssertEqual(catalog.mkvalidatorCommit, "fixture")
        XCTAssertEqual(catalog.upstreamBaseline, "baseline")
        XCTAssertEqual(catalog.allEntries.map(\.code), ["ERR100", "ERR200", "WRN100", "WRN200"])
        XCTAssertEqual(catalog.entry(for: "ERR100")?.severity, .error)
        XCTAssertEqual(catalog.entry(for: "ERR100")?.route, .manual)
        XCTAssertEqual(catalog.entry(for: "err200")?.route, .mkvmergeThenMkclean)
        XCTAssertEqual(catalog.entry(for: "WRN100")?.route, .mkclean)
        XCTAssertEqual(catalog.entry(for: "wrn200")?.title, "Ignore")
        XCTAssertEqual(catalog.entry(for: "wrn200")?.route, .ignore)
        XCTAssertNil(catalog.entry(for: "ERR999"))

        XCTAssertThrowsError(try DiagnosticCatalog.load(from: Data("{".utf8)))
        XCTAssertThrowsError(try DiagnosticCatalog.load(from: Data("{\"schemaVersion\":1}".utf8)))
    }

    func testMKValidatorParserReadsDiagnosticsTracksAndLayout() {
        let result = MKValidatorParser.parse(
            stdout: Fixtures.validatorStdout,
            stderr: Fixtures.validatorStderr,
            exitCode: 0
        )

        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.filePath, "/tmp/library/movie.mkv")
        XCTAssertEqual(result.creator, "libmatroska 1.7.1 + mkvmerge 104.0")
        XCTAssertEqual(result.tracks, [
            MKValidatorTrack(number: 1, codecID: "V_MPEG4/ISO/AVC", bitsPerSecond: 2_500_000),
            MKValidatorTrack(number: 2, codecID: "A_AAC", bitsPerSecond: 128_000),
        ])
        XCTAssertEqual(result.diagnostics, [
            MKValidatorDiagnostic(code: "ERR003", message: "EBML head not found", severity: .error),
            MKValidatorDiagnostic(code: "WRN801", message: "The segment has no SeekHead section", severity: .warning),
            MKValidatorDiagnostic(code: "WRN307", message: "codec should be uppercase", severity: .warning),
            MKValidatorDiagnostic(code: "ERR00A", message: "missing cue duration", severity: .error),
        ])
        XCTAssertEqual(result.errorCount, 2)
        XCTAssertEqual(result.warningCount, 2)
        XCTAssertTrue(result.appearsValid)
        XCTAssertTrue(result.cuesAtFront)
        XCTAssertTrue(result.isWebOptimized)
        XCTAssertFalse(result.couldNotOpen)
    }

    func testMKValidatorParserOpenFailureAndCuePlacement() {
        let closed = MKValidatorParser.parse(
            stdout: "",
            stderr: "Could not open file \"/missing.mkv\"\n",
            exitCode: -2
        )
        XCTAssertTrue(closed.couldNotOpen)
        XCTAssertEqual(closed.filePath, "/missing.mkv")
        XCTAssertFalse(closed.appearsValid)
        XCTAssertEqual(closed.exitCode, -2)
        XCTAssertTrue(closed.diagnostics.isEmpty)

        let invalid = MKValidatorParser.parse(
            stdout: "ERR0GG: not a hex code\n",
            stderr: "ERR003: EBML head not found\n",
            exitCode: 1
        )
        XCTAssertEqual(invalid.diagnostics.map(\.code), ["ERR003"])
        XCTAssertFalse(invalid.appearsValid)
        XCTAssertFalse(invalid.cuesAtFront)
        XCTAssertFalse(invalid.isWebOptimized)

        let front = MKValidatorParser.parse(
            stdout: "cues are at the front\n",
            stderr: "",
            exitCode: 0
        )
        XCTAssertTrue(front.cuesAtFront)
        XCTAssertFalse(front.isWebOptimized)
        XCTAssertTrue(front.appearsValid)

        let later = MKValidatorParser.parse(
            stdout: "Cluster at 10\nCues at 99\n",
            stderr: "",
            exitCode: 0
        )
        XCTAssertFalse(later.cuesAtFront)
        XCTAssertFalse(later.isWebOptimized)
    }

    func testMKCleanParserSkipsV2ElementsAndReportsProgress() throws {
        let cleaned = MKCleanParser.parse(
            stdout: Fixtures.mkcleanStdout,
            stderr: "",
            exitCode: 0
        )
        XCTAssertEqual(cleaned.exitCode, 0)
        XCTAssertTrue(cleaned.success)
        XCTAssertEqual(cleaned.skippedV2Elements, ["Colour", "Projection"])
        XCTAssertEqual(cleaned.errorLines, [])
        XCTAssertEqual(try progress(cleaned.progress), 1, accuracy: 0.000_001)

        let failed = MKCleanParser.parse(
            stdout: "Progress 1/1: 250%\n",
            stderr: "Error: failed to write the output file\nCould not allocate the buffer\n",
            exitCode: 1
        )
        XCTAssertEqual(failed.exitCode, 1)
        XCTAssertFalse(failed.success)
        XCTAssertEqual(failed.skippedV2Elements, [])
        XCTAssertEqual(failed.errorLines, [
            "Error: failed to write the output file",
            "Could not allocate the buffer",
        ])
        XCTAssertEqual(try progress(failed.progress), 1, accuracy: 0.000_001)

        let quiet = MKCleanParser.parse(stdout: "Cleaning finished\n", stderr: "", exitCode: 2)
        XCTAssertFalse(quiet.success)
        XCTAssertNil(quiet.progress)
        XCTAssertTrue(quiet.errorLines.isEmpty)
    }

    func testMKVMergeParserReadsIdentifyJSONAndRunOutput() throws {
        let identified = MKVMergeParser.parseIdentifyJSON(Fixtures.mkvmergeIdentifyJSON)
        XCTAssertEqual(identified.fileName, "movie.mkv")
        XCTAssertEqual(identified.containerType, "Matroska")
        XCTAssertTrue(identified.recognized)
        XCTAssertTrue(identified.supported)
        XCTAssertEqual(identified.tracks, [
            MKVMergeTrack(
                id: 0,
                type: "video",
                codec: "MPEG-4p10/AVC/h.264",
                codecID: "V_MPEG4/ISO/AVC",
                language: "und"
            ),
            MKVMergeTrack(id: 2, type: "audio", codec: "AAC", codecID: nil, language: nil),
        ])

        let rejected = MKVMergeParser.parseIdentifyJSON("not json")
        XCTAssertNil(rejected.fileName)
        XCTAssertNil(rejected.containerType)
        XCTAssertFalse(rejected.recognized)
        XCTAssertFalse(rejected.supported)
        XCTAssertTrue(rejected.tracks.isEmpty)

        let unsupported = MKVMergeParser.parseIdentifyJSON(
            "{\"container\":{\"recognized\":true,\"supported\":false,\"type\":\"AVI\"},\"tracks\":[]}"
        )
        XCTAssertEqual(unsupported.containerType, "AVI")
        XCTAssertTrue(unsupported.recognized)
        XCTAssertFalse(unsupported.supported)

        let run = MKVMergeParser.parseRunOutput(
            stdout: Fixtures.mkvmergeRunStdout,
            stderr: "Error: the output file could not be created\n",
            exitCode: 2
        )
        XCTAssertEqual(run.exitCode, 2)
        XCTAssertEqual(run.status, .error)
        XCTAssertEqual(run.warningLines, ["Warning: aspect ratio looks off"])
        XCTAssertEqual(run.errorLines, ["Error: the output file could not be created"])
        XCTAssertEqual(try progress(run.progress), 1, accuracy: 0.000_001)

        XCTAssertEqual(MKVMergeParser.parseRunOutput(stdout: "", stderr: "", exitCode: 0).status, .ok)
        XCTAssertEqual(MKVMergeParser.parseRunOutput(stdout: "", stderr: "", exitCode: 1).status, .warnings)
        XCTAssertEqual(MKVMergeParser.parseRunOutput(stdout: "", stderr: "", exitCode: 9).status, .error)
    }

    func testScanManifestJSONAndCSVFixtures() throws {
        let modifiedAt = try date("2026-03-01T08:30:00Z")
        let manifest = ScanManifest(
            schemaVersion: 1,
            generatedAt: modifiedAt,
            toolVersions: ["mkvmerge": "104.0", "mkclean": "0.9.0"],
            entries: [
                manifestEntry(
                    path: "movie.mkv",
                    fileSizeBytes: 4096,
                    modifiedAt: modifiedAt
                ),
                manifestEntry(
                    path: "dir,\"odd\",name.mkv",
                    fileSizeBytes: 12,
                    modifiedAt: modifiedAt,
                    status: "needs-repair",
                    exitCode: 2,
                    errorCodes: ["ERR003", "ERR005"],
                    warningCodes: ["WRN307", "WRN801"],
                    recommendedRoute: "mkvmerge_then_mkclean"
                ),
                manifestEntry(
                    path: "a\nb.mkv",
                    fileSizeBytes: 1,
                    modifiedAt: modifiedAt,
                    status: "bad",
                    exitCode: 1,
                    recommendedRoute: "manual"
                ),
            ]
        )

        let decoded = try ScanManifest.decodeJSON(Data(Fixtures.manifestJSON.utf8))
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.generatedAt, modifiedAt)
        XCTAssertEqual(decoded.toolVersions, ["mkclean": "0.9.0", "mkvmerge": "104.0"])
        XCTAssertEqual(decoded.entries.count, 1)
        XCTAssertEqual(decoded.entries[0].path, "movie.mkv")
        XCTAssertEqual(decoded.entries[0].fileSizeBytes, 4096)
        XCTAssertEqual(decoded.entries[0].errorCodes, ["ERR003"])
        XCTAssertEqual(decoded.entries[0].warningCodes, ["WRN307"])
        XCTAssertEqual(decoded.entries[0].recommendedRoute, "manual")

        let encoded = try ScanManifest.encodeJSON(manifest)
        let text = String(decoding: encoded, as: UTF8.self)
        XCTAssertTrue(text.hasSuffix("\n"))
        try assertJSONKeyOrder(text)
        let roundTrip = try ScanManifest.decodeJSON(encoded)
        XCTAssertEqual(roundTrip, manifest)

        XCTAssertEqual(ScanManifest.exportCSV(manifest), Fixtures.manifestCSV)
        XCTAssertThrowsError(try ScanManifest.decodeJSON(Data("{\"schemaVersion\":1}".utf8)))
    }

    func testStalenessCheckerFreshStaleAndMissingSnapshots() throws {
        let modifiedAt = try date("2026-03-01T08:30:00Z")
        let entry = manifestEntry(path: "/tmp/movie.mkv", fileSizeBytes: 10, modifiedAt: modifiedAt)

        XCTAssertEqual(
            StalenessChecker.check(
                entry: entry,
                current: FileSnapshot(exists: true, fileSizeBytes: 10, modifiedAt: modifiedAt)
            ),
            .fresh
        )
        XCTAssertEqual(
            StalenessChecker.check(
                entry: entry,
                current: FileSnapshot(
                    exists: true,
                    fileSizeBytes: 10,
                    modifiedAt: modifiedAt.addingTimeInterval(0.999)
                )
            ),
            .fresh
        )
        XCTAssertEqual(
            StalenessChecker.check(
                entry: entry,
                current: FileSnapshot(exists: false, fileSizeBytes: 10, modifiedAt: modifiedAt)
            ),
            .missing
        )
        XCTAssertEqual(
            StalenessChecker.check(
                entry: entry,
                current: FileSnapshot(
                    exists: true,
                    fileSizeBytes: 11,
                    modifiedAt: modifiedAt.addingTimeInterval(-1)
                )
            ),
            .stale(reason: "file size changed from 10 to 11; modification date changed")
        )
        XCTAssertEqual(
            StalenessChecker.check(
                entry: entry,
                current: FileSnapshot(exists: true, fileSizeBytes: nil, modifiedAt: nil)
            ),
            .stale(reason: "file size is unavailable; modification date is unavailable")
        )
    }

    func testStalenessCheckerFileManagerFreshStaleAndMissing() throws {
        let fileManager = FileManager.default
        let url = fileManager.temporaryDirectory.appendingPathComponent("mkvtemper-\(UUID().uuidString).bin")
        try Data(repeating: 1, count: 32).write(to: url)
        defer { try? fileManager.removeItem(at: url) }

        let attributes = try fileManager.attributesOfItem(atPath: url.path)
        let size = try XCTUnwrap(fileSize(attributes[.size]))
        let modifiedAt = try XCTUnwrap(attributes[.modificationDate] as? Date)
        let freshEntry = manifestEntry(path: url.path, fileSizeBytes: size, modifiedAt: modifiedAt)
        XCTAssertEqual(StalenessChecker.check(entry: freshEntry, fileManager: fileManager), .fresh)

        let staleEntry = manifestEntry(path: url.path, fileSizeBytes: size + 1, modifiedAt: modifiedAt)
        XCTAssertEqual(
            StalenessChecker.check(entry: staleEntry, fileManager: fileManager),
            .stale(reason: "file size changed from \(size + 1) to \(size)")
        )

        let missingEntry = manifestEntry(
            path: url.path + ".missing",
            fileSizeBytes: size,
            modifiedAt: modifiedAt
        )
        XCTAssertEqual(StalenessChecker.check(entry: missingEntry, fileManager: fileManager), .missing)
    }

    func testRepairAdvisorRoutesEveryOutcome() throws {
        let catalog = try DiagnosticCatalog.load(from: Data(Fixtures.catalogJSON.utf8))

        let clean = RepairAdvisor.advise(result: validatorResult(), catalog: catalog)
        XCTAssertEqual(clean.route, .ignore)
        XCTAssertEqual(clean.reasons, ["No diagnostics. No repair needed."])
        XCTAssertEqual(clean.errorCodes, [])
        XCTAssertEqual(clean.warningCodes, [])

        let ignore = RepairAdvisor.advise(
            result: validatorResult(diagnostics: [diagnostic("WRN200", "fine", .warning)]),
            catalog: catalog
        )
        XCTAssertEqual(ignore.route, .ignore)
        XCTAssertEqual(ignore.reasons, ["WRN200: Ignore"])
        XCTAssertEqual(ignore.warningCodes, ["WRN200"])

        let mkclean = RepairAdvisor.advise(
            result: validatorResult(diagnostics: [diagnostic("WRN100", "cues", .warning)]),
            catalog: catalog
        )
        XCTAssertEqual(mkclean.route, .mkclean)
        XCTAssertEqual(mkclean.reasons, ["WRN100: Clean"])
        XCTAssertEqual(mkclean.warningCodes, ["WRN100"])

        let remux = RepairAdvisor.advise(
            result: validatorResult(diagnostics: [diagnostic("ERR200", "structure", .error)]),
            catalog: catalog
        )
        XCTAssertEqual(remux.route, .mkvmergeThenMkclean)
        XCTAssertEqual(remux.reasons, ["ERR200: Remux"])
        XCTAssertEqual(remux.errorCodes, ["ERR200"])

        let manual = RepairAdvisor.advise(
            result: validatorResult(diagnostics: [diagnostic("ERR100", "unsafe", .error)]),
            catalog: catalog
        )
        XCTAssertEqual(manual.route, .manual)
        XCTAssertEqual(manual.reasons, ["ERR100: Manual"])
        XCTAssertEqual(manual.errorCodes, ["ERR100"])

        let opened = RepairAdvisor.advise(
            result: validatorResult(
                exitCode: 0,
                diagnostics: [diagnostic("ERR100", "unsafe", .error)],
                couldNotOpen: true
            ),
            catalog: catalog
        )
        XCTAssertEqual(opened.route, .manual)
        XCTAssertEqual(opened.reasons, ["The file could not be opened."])
        XCTAssertEqual(opened.errorCodes, ["ERR100"])

        let openCode = RepairAdvisor.advise(
            result: validatorResult(exitCode: -2),
            catalog: catalog
        )
        XCTAssertEqual(openCode.route, .manual)
        XCTAssertEqual(openCode.reasons, ["The file could not be opened."])

        let bareFailure = RepairAdvisor.advise(
            result: validatorResult(exitCode: 7),
            catalog: catalog
        )
        XCTAssertEqual(bareFailure.route, .manual)
        XCTAssertEqual(bareFailure.reasons, ["mkvalidator exited with 7 and printed no diagnostics."])

        let unknownWarning = RepairAdvisor.advise(
            result: validatorResult(diagnostics: [diagnostic("WRN0FF", "odd", .warning)]),
            catalog: catalog
        )
        XCTAssertEqual(unknownWarning.route, .mkclean)
        XCTAssertEqual(unknownWarning.reasons, ["WRN0FF: unknown warning"])
        XCTAssertEqual(unknownWarning.warningCodes, ["WRN0FF"])

        let unknownError = RepairAdvisor.advise(
            result: validatorResult(diagnostics: [diagnostic("ERR0FF", "odd", .error)]),
            catalog: catalog
        )
        XCTAssertEqual(unknownError.route, .manual)
        XCTAssertEqual(unknownError.reasons, ["ERR0FF: unknown error"])
        XCTAssertEqual(unknownError.errorCodes, ["ERR0FF"])

        let mixed = RepairAdvisor.advise(
            result: validatorResult(diagnostics: [
                diagnostic("WRN100", "cues", .warning),
                diagnostic("ERR200", "structure", .error),
                diagnostic("WRN200", "fine", .warning),
                diagnostic("ERR100", "unsafe", .error),
                diagnostic("ERR100", "unsafe again", .error),
            ]),
            catalog: catalog
        )
        XCTAssertEqual(mixed.route, .manual)
        XCTAssertEqual(mixed.reasons, [
            "WRN100: Clean",
            "ERR200: Remux",
            "WRN200: Ignore",
            "ERR100: Manual",
        ])
        XCTAssertEqual(mixed.errorCodes, ["ERR100", "ERR200"])
        XCTAssertEqual(mixed.warningCodes, ["WRN100", "WRN200"])

        let remuxBeatsClean = RepairAdvisor.advise(
            result: validatorResult(diagnostics: [
                diagnostic("WRN100", "cues", .warning),
                diagnostic("ERR200", "structure", .error),
            ]),
            catalog: catalog
        )
        XCTAssertEqual(remuxBeatsClean.route, .mkvmergeThenMkclean)

        let cleanBeatsIgnore = RepairAdvisor.advise(
            result: validatorResult(diagnostics: [
                diagnostic("WRN200", "fine", .warning),
                diagnostic("WRN100", "cues", .warning),
            ]),
            catalog: catalog
        )
        XCTAssertEqual(cleanBeatsIgnore.route, .mkclean)
    }

    func testRepairAdvisorUsesParsedDiagnosticsAgainstBundledCatalog() throws {
        let catalog = try DiagnosticCatalog.load()
        let parsed = MKValidatorParser.parse(
            stdout: "",
            stderr: """
            WRN801: The segment has no SeekHead section
            WRN307: codec should be uppercase
            ERR003: EBML head not found
            """,
            exitCode: 2
        )
        let advice = RepairAdvisor.advise(result: parsed, catalog: catalog)
        let manual = try XCTUnwrap(catalog.entry(for: "ERR003"))
        let clean = try XCTUnwrap(catalog.entry(for: "WRN801"))
        let ignore = try XCTUnwrap(catalog.entry(for: "WRN307"))
        XCTAssertEqual(manual.route, .manual)
        XCTAssertEqual(clean.route, .mkclean)
        XCTAssertEqual(ignore.route, .ignore)
        XCTAssertEqual(advice.route, .manual)
        XCTAssertEqual(advice.reasons, [
            "\(clean.code): \(clean.title)",
            "\(ignore.code): \(ignore.title)",
            "\(manual.code): \(manual.title)",
        ])
        XCTAssertEqual(advice.errorCodes, ["ERR003"])
        XCTAssertEqual(advice.warningCodes, ["WRN307", "WRN801"])
    }

    private func date(_ iso: String) throws -> Date {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return try XCTUnwrap(formatter.date(from: iso))
    }

    private func progress(_ value: Double?) throws -> Double {
        try XCTUnwrap(value)
    }

    private func fileSize(_ value: Any?) -> Int64? {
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

    private func manifestEntry(
        path: String,
        fileSizeBytes: Int64,
        modifiedAt: Date,
        status: String = "ok",
        exitCode: Int = 0,
        errorCodes: [String] = [],
        warningCodes: [String] = [],
        recommendedRoute: String = "ignore"
    ) -> ScanManifestEntry {
        ScanManifestEntry(
            path: path,
            fileSizeBytes: fileSizeBytes,
            modifiedAt: modifiedAt,
            status: status,
            exitCode: exitCode,
            errorCodes: errorCodes,
            warningCodes: warningCodes,
            recommendedRoute: recommendedRoute
        )
    }

    private func diagnostic(
        _ code: String,
        _ message: String,
        _ severity: DiagnosticSeverity
    ) -> MKValidatorDiagnostic {
        MKValidatorDiagnostic(code: code, message: message, severity: severity)
    }

    private func validatorResult(
        exitCode: Int32 = 0,
        diagnostics: [MKValidatorDiagnostic] = [],
        couldNotOpen: Bool = false
    ) -> MKValidatorResult {
        MKValidatorResult(
            exitCode: exitCode,
            diagnostics: diagnostics,
            tracks: [],
            creator: nil,
            filePath: nil,
            appearsValid: false,
            isWebOptimized: false,
            cuesAtFront: false,
            errorCount: diagnostics.filter { $0.severity == .error }.count,
            warningCount: diagnostics.filter { $0.severity == .warning }.count,
            couldNotOpen: couldNotOpen
        )
    }

    private func assertJSONKeyOrder(_ text: String) throws {
        let entries = try XCTUnwrap(text.range(of: "\"entries\""))
        let generated = try XCTUnwrap(text.range(of: "\"generatedAt\""))
        let schema = try XCTUnwrap(text.range(of: "\"schemaVersion\""))
        let tools = try XCTUnwrap(text.range(of: "\"toolVersions\""))
        XCTAssertLessThan(entries.lowerBound, generated.lowerBound)
        XCTAssertLessThan(generated.lowerBound, schema.lowerBound)
        XCTAssertLessThan(schema.lowerBound, tools.lowerBound)

        let entryKeys = [
            "\"errorCodes\"",
            "\"exitCode\"",
            "\"fileSizeBytes\"",
            "\"modifiedAt\"",
            "\"path\"",
            "\"recommendedRoute\"",
            "\"status\"",
            "\"warningCodes\"",
        ]
        var search = entries.upperBound
        for needle in entryKeys {
            let range = try XCTUnwrap(text.range(of: needle, range: search..<generated.lowerBound))
            search = range.upperBound
        }
    }
}

private enum Fixtures {
    static let catalogJSON = """
    {
      "schemaVersion": 2,
      "mkvalidatorCommit": "fixture",
      "upstreamBaseline": "baseline",
      "codes": [
        {"code": "ERR100", "title": "Manual", "meaning": "Inspect the file.", "severity": "error", "route": "manual"},
        {"code": "ERR200", "title": "Remux", "meaning": "Remux, then clean.", "severity": "error", "route": "mkvmerge_then_mkclean"},
        {"code": "WRN100", "title": "Clean", "meaning": "mkclean can rewrite cues.", "severity": "warning", "route": "mkclean"},
        {"code": "WRN200", "title": "Ignore", "meaning": "No repair is required.", "severity": "warning", "route": "ignore"}
      ]
    }
    """

    static let validatorStdout = """
    file "/tmp/library/movie.mkv"
    created with libmatroska 1.7.1 + mkvmerge 104.0
    Track #1 V_MPEG4/ISO/AVC 2500000 bits/s
    Track #2 A_AAC 128000 bits/s
    Cues at 128
    Cluster at 4096
    the file appears to be valid
    """

    static let validatorStderr = """
    ERR003: EBML head not found\rWRN801: The segment has no SeekHead section
    WRN307: codec should be uppercase
    ERR00A: missing cue duration
    """

    static let mkcleanStdout = """
    Progress 1/4: 25%
    The Colour element at 12 is not part of profile 'matroska v2', skipping
    The Projection element at 40 is not part of profile 'matroska v2', skipping
    Progress 4/4: 100%
    Cleaning finished
    """

    static let mkvmergeIdentifyJSON = """
    {
      "file_name": "movie.mkv",
      "container": {"recognized": true, "supported": true, "type": "Matroska"},
      "tracks": [
        {
          "id": 0,
          "type": "video",
          "codec": "MPEG-4p10/AVC/h.264",
          "properties": {"codec_id": "V_MPEG4/ISO/AVC", "language": "und"}
        },
        {"type": "video", "codec": "skipped"},
        {"id": 2, "type": "audio", "codec": "AAC"}
      ]
    }
    """

    static let mkvmergeRunStdout = """
    Progress: 40%
    Warning: aspect ratio looks off
    Progress: 100%
    """

    static let manifestJSON = """
    {
      "entries": [
        {
          "errorCodes": ["ERR003"],
          "exitCode": 2,
          "fileSizeBytes": 4096,
          "modifiedAt": "2026-03-01T08:30:00Z",
          "path": "movie.mkv",
          "recommendedRoute": "manual",
          "status": "error",
          "warningCodes": ["WRN307"]
        }
      ],
      "generatedAt": "2026-03-01T08:30:00Z",
      "schemaVersion": 1,
      "toolVersions": {"mkclean": "0.9.0", "mkvmerge": "104.0"}
    }
    """

    static let manifestCSV = [
        "path,fileSizeBytes,modifiedAt,status,exitCode,errorCodes,warningCodes,recommendedRoute",
        "movie.mkv,4096,2026-03-01T08:30:00Z,ok,0,,,ignore",
        "\"dir,\"\"odd\"\",name.mkv\",12,2026-03-01T08:30:00Z,needs-repair,2,ERR003;ERR005,WRN307;WRN801,mkvmerge_then_mkclean",
        "\"a\nb.mkv\",1,2026-03-01T08:30:00Z,bad,1,,,manual",
    ].joined(separator: "\r\n") + "\r\n"
}
