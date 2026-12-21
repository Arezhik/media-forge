import Combine
import Foundation
import MediaCore
import MKVTemperCore

/// One mkvalidator invocation. Sendable so it can leave `VolumeReadGate`.
private struct ValidatorCapture: Sendable {
    var status: Int32
    var standardOutput: Data
    var standardError: Data
    var fileSizeBytes: Int64
    var modifiedAt: Date
}

/// Size and mtime only. Scan Mode never opens a media file for writing.
private struct ReadOnlyFileFacts: Sendable {
    var bytes: Int64
    var modified: Date
}

private func readOnlyFileFacts(at path: String) -> ReadOnlyFileFacts {
    guard let values = try? FileManager.default.attributesOfItem(atPath: path) else {
        return ReadOnlyFileFacts(bytes: 0, modified: Date(timeIntervalSince1970: 0))
    }
    let bytes = (values[.size] as? NSNumber)?.int64Value ?? 0
    let modified = (values[.modificationDate] as? Date) ?? Date(timeIntervalSince1970: 0)
    return ReadOnlyFileFacts(bytes: bytes, modified: modified)
}

private func toolText(_ data: Data) -> String {
    String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
}

/// Scan Mode state. Fix actions record a selection and wait for Phase 2.
@MainActor
final class ScanModel: ObservableObject {
    enum Mode: String, Equatable {
        case scan
        case fix
    }

    enum SeverityFilter: String, CaseIterable, Equatable {
        case all
        case errors
        case warnings
        case valid
        case failed
    }

    /// Which Fix button the post-scan sheet recorded. Phase 2 consumes it.
    enum RecordedFix: Equatable {
        case errorsOnly
        case errorsAndWarnings
    }

    struct Diagnostic: Identifiable, Hashable {
        let id: String
        let code: String
        let message: String
        let severity: String
        let title: String
        let meaning: String
    }

    struct ScanRow: Identifiable, Hashable {
        let id: UUID
        let url: URL
        let path: String
        let displayPath: String
        let fileSizeBytes: Int64
        let modifiedAt: Date
        let badge: ScanBadge
        let exitCode: Int
        let errorCount: Int
        let warningCount: Int
        let errorCodes: [String]
        let warningCodes: [String]
        let diagnostics: [Diagnostic]
        let recommendedRoute: String
        let rawOutput: String

        // ScanBadge is Equatable but not Hashable. Hash the manifest string.
        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
            hasher.combine(url)
            hasher.combine(path)
            hasher.combine(displayPath)
            hasher.combine(fileSizeBytes)
            hasher.combine(modifiedAt)
            hasher.combine(badge.rawValue)
            hasher.combine(exitCode)
            hasher.combine(errorCount)
            hasher.combine(warningCount)
            hasher.combine(errorCodes)
            hasher.combine(warningCodes)
            hasher.combine(diagnostics)
            hasher.combine(recommendedRoute)
            hasher.combine(rawOutput)
        }
    }

    static let cannedScanArgument = "--uitest-canned-scan"
    static let fixModeNotice = "Fix Mode arrives in Phase 2"
    static let jsonExportSuffix = ".mkvtemper-scan.json"
    static let csvExportSuffix = ".mkvtemper-scan.csv"

    @Published var mode: Mode = .scan
    @Published var severityFilter: SeverityFilter = .all
    @Published private(set) var rows: [ScanRow] = []
    @Published private(set) var intakeNotices: [String] = []
    @Published private(set) var roots: [String] = []
    @Published private(set) var isScanning = false
    @Published var isShowingPostScanSheet = false
    @Published private(set) var postScanNotice: String?
    @Published var selectedRowIDs: Set<UUID> = []
    /// Add Folder, Add Files, and drops append here. Scan runs this list.
    @Published private(set) var queuedPaths: [String] = []
    /// Known after intake. Completed count is `rows.count`.
    @Published private(set) var progressTotal: Int = 0
    @Published private(set) var recordedFix: RecordedFix?
    @Published private(set) var isRequestingExport = false
    @Published private(set) var scanError: String?
    @Published private(set) var toolVersions: [String: String] = [:]

    private let gate = VolumeReadGate()
    private var scanTask: Task<Void, Never>?
    private var scanGeneration = 0

    init(arguments: [String] = CommandLine.arguments) {
        if arguments.contains(Self.cannedScanArgument) {
            loadCannedScan()
        }
    }

    var filteredRows: [ScanRow] {
        switch severityFilter {
        case .all:
            return rows
        case .errors:
            return rows.filter { $0.badge == .errors }
        case .warnings:
            return rows.filter { $0.badge == .warnings }
        case .valid:
            return rows.filter { $0.badge == .valid }
        case .failed:
            return rows.filter { $0.badge == .failed }
        }
    }

    static func jsonExportFileName(stem: String = "Scan") -> String {
        stem + jsonExportSuffix
    }

    static func csvExportFileName(stem: String = "Scan") -> String {
        stem + csvExportSuffix
    }

    /// Recursive `.mkv` intake, then one mkvalidator process at a time.
    func scan(paths: [String]) {
        scanTask?.cancel()
        scanGeneration += 1
        let generation = scanGeneration
        scanTask = Task { await runScan(paths: paths, generation: generation) }
    }

    func fixErrorsOnly() {
        recordedFix = .errorsOnly
        selectedRowIDs = Set(rows.filter { $0.badge == .errors }.map(\.id))
        postScanNotice = Self.fixModeNotice
    }

    func fixErrorsAndWarnings() {
        recordedFix = .errorsAndWarnings
        selectedRowIDs = Set(rows.filter { $0.badge == .errors || $0.badge == .warnings }.map(\.id))
        postScanNotice = Self.fixModeNotice
    }

    func exportScan() {
        isRequestingExport = true
    }

    func dismissPostScan() {
        isShowingPostScanSheet = false
    }

    func cancelScan() {
        scanGeneration += 1
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }

    func enqueue(paths: [String]) {
        for path in paths {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !queuedPaths.contains(trimmed) else { continue }
            queuedPaths.append(trimmed)
        }
    }

    /// Folders and `.mkv` files join the queue. Other files are skipped.
    func enqueueDrop(_ urls: [URL]) {
        var accepted: [String] = []
        for url in urls {
            let path = url.path
            guard !path.isEmpty else { continue }
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            if exists, isDirectory.boolValue {
                accepted.append(path)
            } else if url.pathExtension.lowercased() == "mkv" {
                accepted.append(path)
            }
        }
        enqueue(paths: accepted)
    }

    func scanQueued() {
        guard !isScanning, !queuedPaths.isEmpty else { return }
        scan(paths: queuedPaths)
    }

    /// Empties the input queue and the result rows.
    func clearQueue() {
        cancelScan()
        queuedPaths = []
        rows = []
        roots = []
        intakeNotices = []
        selectedRowIDs = []
        progressTotal = 0
        scanError = nil
        postScanNotice = nil
        isShowingPostScanSheet = false
        isRequestingExport = false
        recordedFix = nil
    }

    func finishExportRequest() {
        isRequestingExport = false
    }

    func reportExportError(_ error: Error) {
        scanError = error.localizedDescription
    }

    func badgeCount(_ badge: ScanBadge) -> Int {
        rows.reduce(into: 0) { count, row in
            if row.badge == badge {
                count += 1
            }
        }
    }

    var progressCompleted: Int { rows.count }

    var progressFraction: Double {
        guard progressTotal > 0 else { return 0 }
        return min(1, Double(progressCompleted) / Double(progressTotal))
    }

    var progressLabel: String {
        let total = progressTotal
        let done = progressCompleted
        let percent = total > 0 ? Int((Double(done) / Double(total) * 100).rounded()) : 0
        return "\(done)/\(total) · \(percent)%"
    }

    var progressVoiceOver: String {
        let total = progressTotal
        let done = progressCompleted
        let percent = total > 0 ? Int((Double(done) / Double(total) * 100).rounded()) : 0
        return "\(done) of \(total) files, \(percent) percent"
    }

    var inspectedRow: ScanRow? {
        if let match = filteredRows.first(where: { selectedRowIDs.contains($0.id) }) {
            return match
        }
        return rows.first { selectedRowIDs.contains($0.id) }
    }

    func makeManifest(generatedAt: Date = Date()) -> ScanManifest {
        let entries = rows.map { row in
            ScanExport.makeEntry(
                path: row.path,
                fileSizeBytes: row.fileSizeBytes,
                modifiedAt: row.modifiedAt,
                badge: row.badge,
                exitCode: row.exitCode,
                errorCodes: row.errorCodes,
                warningCodes: row.warningCodes,
                recommendedRoute: row.recommendedRoute
            )
        }
        return ScanExport.makeManifest(
            generatedAt: generatedAt,
            toolVersions: toolVersions,
            entries: entries
        )
    }

    func exportJSON(to url: URL) throws {
        let data = try ScanExport.exportJSON(makeManifest())
        try data.write(to: url, options: .atomic)
    }

    func exportCSV(to url: URL) throws {
        let csv = ScanExport.exportCSV(makeManifest())
        try Data(csv.utf8).write(to: url, options: .atomic)
    }

    /// Deterministic rows for `--uitest-canned-scan`. Does not run mkvalidator.
    func loadCannedScan() {
        let root = "/tmp/MKVTemperUITest"
        let epoch = Date(timeIntervalSince1970: 1_700_000_000)
        roots = [root]
        intakeNotices = []
        scanError = nil
        isScanning = false
        isRequestingExport = false
        recordedFix = nil
        selectedRowIDs = []
        mode = .scan
        toolVersions = [
            "mkvalidator": "uitest",
            "mkclean": "uitest",
            "mkvmerge": "uitest"
        ]
        rows = [
            cannedRow(
                id: "10000000-0000-4000-8000-000000000001",
                name: "valid.mkv",
                root: root,
                bytes: 1_048_576,
                modified: epoch,
                badge: .valid,
                exitCode: 0,
                errorCount: 0,
                warningCount: 0,
                errorCodes: [],
                warningCodes: [],
                diagnostics: [],
                route: RepairRoute.ignore.rawValue,
                rawOutput: "the file appears to be valid"
            ),
            cannedRow(
                id: "10000000-0000-4000-8000-000000000002",
                name: "warnings.mkv",
                root: root,
                bytes: 2_097_152,
                modified: epoch.addingTimeInterval(60),
                badge: .warnings,
                exitCode: 0,
                errorCount: 0,
                warningCount: 1,
                errorCodes: [],
                warningCodes: ["WRN800"],
                diagnostics: [
                    Diagnostic(
                        id: "WRN800-0",
                        code: "WRN800",
                        message: "The segment has Clusters but no Cues section (bad for seeking)",
                        severity: DiagnosticSeverity.warning.rawValue,
                        title: "The segment has Clusters but no Cues section (bad for seeking)",
                        meaning: "Seeking or container layout is affected."
                    )
                ],
                route: RepairRoute.mkclean.rawValue,
                rawOutput: "WRN800: The segment has Clusters but no Cues section (bad for seeking)"
            ),
            cannedRow(
                id: "10000000-0000-4000-8000-000000000003",
                name: "errors.mkv",
                root: root,
                bytes: 3_145_728,
                modified: epoch.addingTimeInterval(120),
                badge: .errors,
                exitCode: 1,
                errorCount: 1,
                warningCount: 0,
                errorCodes: ["ERR312"],
                warningCodes: [],
                diagnostics: [
                    Diagnostic(
                        id: "ERR312-0",
                        code: "ERR312",
                        message: "CueEntry Track # N d and timestamp N ms not found",
                        severity: DiagnosticSeverity.error.rawValue,
                        title: "CueEntry Track # N d and timestamp N ms not found",
                        meaning: "Seeking or container layout is affected."
                    )
                ],
                route: RepairRoute.mkclean.rawValue,
                rawOutput: "ERR312: CueEntry Track # N d and timestamp N ms not found"
            ),
            cannedRow(
                id: "10000000-0000-4000-8000-000000000004",
                name: "failed.mkv",
                root: root,
                bytes: 0,
                modified: epoch.addingTimeInterval(180),
                badge: .failed,
                exitCode: -2,
                errorCount: 0,
                warningCount: 0,
                errorCodes: [],
                warningCodes: [],
                diagnostics: [],
                route: RepairRoute.manual.rawValue,
                rawOutput: "could not open the file"
            )
        ]
        progressTotal = rows.count
        postScanNotice = nil
        isShowingPostScanSheet = true
    }

    private func runScan(paths: [String], generation: Int) async {
        guard generation == scanGeneration else { return }
        isScanning = true
        isRequestingExport = false
        isShowingPostScanSheet = false
        postScanNotice = nil
        recordedFix = nil
        selectedRowIDs = []
        scanError = nil
        rows = []
        roots = paths
        progressTotal = 0
        defer {
            if generation == scanGeneration {
                isScanning = false
            }
        }

        let intake = await Task.detached(priority: .userInitiated) {
            FileIntake.collect(paths: paths, accepted: ["mkv"], listing: .live)
        }.value
        guard generation == scanGeneration, !Task.isCancelled else { return }
        intakeNotices = intake.notices.map { $0.message(fileDescription: ".mkv") }
        progressTotal = intake.sourcePaths.count

        let catalog: DiagnosticCatalog
        do {
            catalog = try DiagnosticCatalog.load()
        } catch {
            scanError = "Could not load the diagnostic catalog (\(error))."
            postScanNotice = scanError
            toolVersions = resolvedToolVersions(catalog: nil)
            isShowingPostScanSheet = true
            return
        }
        toolVersions = resolvedToolVersions(catalog: catalog)

        guard let executable = ToolPaths.mkvalidator()?.path else {
            scanError = "mkvalidator is not in the app Helpers folder or MKVTEMPER_TOOLS_DIR."
            postScanNotice = scanError
            isShowingPostScanSheet = true
            return
        }

        // Global serial loop: the next file starts only after this permit returns.
        // mkvalidator reads the file. Nothing here writes to scanned media.
        for path in intake.sourcePaths {
            guard generation == scanGeneration, !Task.isCancelled else { return }
            do {
                let capture = try await captureValidation(path: path, executable: executable)
                guard generation == scanGeneration, !Task.isCancelled else { return }
                rows.append(makeRow(path: path, roots: paths, capture: capture, catalog: catalog))
            } catch {
                guard generation == scanGeneration, !Task.isCancelled else { return }
                if scanError == nil {
                    scanError = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                }
                rows.append(failedRow(path: path, roots: paths, message: scanError ?? "mkvalidator could not start"))
            }
        }

        guard generation == scanGeneration, !Task.isCancelled else { return }
        isShowingPostScanSheet = true
    }

    private func captureValidation(path: String, executable: String) async throws -> ValidatorCapture {
        let arguments = ValidatorArguments.build(inputPath: path, options: .default)
        return try await gate.withPermit(for: path) {
            let facts = readOnlyFileFacts(at: path)
            let result = try await ToolCommand.run(executable: executable, arguments: arguments)
            return ValidatorCapture(
                status: result.status,
                standardOutput: result.standardOutput,
                standardError: result.standardError,
                fileSizeBytes: facts.bytes,
                modifiedAt: facts.modified
            )
        }
    }

    private func makeRow(
        path: String,
        roots: [String],
        capture: ValidatorCapture,
        catalog: DiagnosticCatalog
    ) -> ScanRow {
        let stdout = toolText(capture.standardOutput)
        let stderr = toolText(capture.standardError)
        let parsed = MKValidatorParser.parse(stdout: stdout, stderr: stderr, exitCode: capture.status)
        let badge = ScanBadge.classify(result: parsed, exitCode: capture.status)
        let advice = RepairAdvisor.advise(result: parsed, catalog: catalog)
        return ScanRow(
            id: UUID(),
            url: URL(fileURLWithPath: path),
            path: path,
            displayPath: ScanExport.relativeDisplayPath(for: path, roots: roots),
            fileSizeBytes: capture.fileSizeBytes,
            modifiedAt: capture.modifiedAt,
            badge: badge,
            exitCode: Int(capture.status),
            errorCount: parsed.errorCount,
            warningCount: parsed.warningCount,
            errorCodes: advice.errorCodes,
            warningCodes: advice.warningCodes,
            diagnostics: enrich(parsed.diagnostics, catalog: catalog),
            recommendedRoute: advice.route.rawValue,
            rawOutput: joinedOutput(stdout: stdout, stderr: stderr)
        )
    }

    private func failedRow(path: String, roots: [String], message: String) -> ScanRow {
        let facts = readOnlyFileFacts(at: path)
        return ScanRow(
            id: UUID(),
            url: URL(fileURLWithPath: path),
            path: path,
            displayPath: ScanExport.relativeDisplayPath(for: path, roots: roots),
            fileSizeBytes: facts.bytes,
            modifiedAt: facts.modified,
            badge: .failed,
            exitCode: -1,
            errorCount: 0,
            warningCount: 0,
            errorCodes: [],
            warningCodes: [],
            diagnostics: [],
            recommendedRoute: RepairRoute.manual.rawValue,
            rawOutput: message
        )
    }

    private func enrich(_ items: [MKValidatorDiagnostic], catalog: DiagnosticCatalog) -> [Diagnostic] {
        items.enumerated().map { offset, item in
            let entry = catalog.entry(for: item.code)
            return Diagnostic(
                id: "\(item.code)-\(offset)",
                code: item.code,
                message: item.message,
                severity: item.severity.rawValue,
                title: entry?.title ?? "",
                meaning: entry?.meaning ?? ""
            )
        }
    }

    private func resolvedToolVersions(catalog: DiagnosticCatalog?) -> [String: String] {
        var versions = [
            "mkvalidator": ToolPaths.mkvalidator()?.path ?? "missing",
            "mkclean": ToolPaths.mkclean()?.path ?? "missing",
            "mkvmerge": ToolPaths.mkvmerge()?.path ?? "missing"
        ]
        if let catalog {
            versions["diagnosticCatalog"] = catalog.mkvalidatorCommit
        }
        return versions
    }

    private func joinedOutput(stdout: String, stderr: String) -> String {
        if stderr.isEmpty { return stdout }
        if stdout.isEmpty { return stderr }
        return stdout + "\n" + stderr
    }

    private func cannedRow(
        id: String,
        name: String,
        root: String,
        bytes: Int64,
        modified: Date,
        badge: ScanBadge,
        exitCode: Int,
        errorCount: Int,
        warningCount: Int,
        errorCodes: [String],
        warningCodes: [String],
        diagnostics: [Diagnostic],
        route: String,
        rawOutput: String
    ) -> ScanRow {
        let path = (root as NSString).appendingPathComponent(name)
        return ScanRow(
            id: UUID(uuidString: id) ?? UUID(),
            url: URL(fileURLWithPath: path),
            path: path,
            displayPath: ScanExport.relativeDisplayPath(for: path, roots: [root]),
            fileSizeBytes: bytes,
            modifiedAt: modified,
            badge: badge,
            exitCode: exitCode,
            errorCount: errorCount,
            warningCount: warningCount,
            errorCodes: errorCodes,
            warningCodes: warningCodes,
            diagnostics: diagnostics,
            recommendedRoute: route,
            rawOutput: rawOutput
        )
    }
}
