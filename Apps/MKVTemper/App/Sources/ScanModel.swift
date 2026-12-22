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

/// Scan Mode and Fix Mode state.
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

    /// Which Fix button the post-scan sheet recorded.
    enum RecordedFix: Equatable {
        case errorsOnly
        case errorsAndWarnings
        case warningsOnly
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
        var fixStatus: FixRowStatus = .ready
        var verificationText: String = "Pending"
        var fixOutputPath: String? = nil
        var fixRawLog: String = ""
        var fixStep: Int = 1
        var fixTotal: Int = 1
        var fixPercent: Int = 0
        var remainingErrorCodes: [String] = []
        var remainingWarningCodes: [String] = []

        // Identity is the row id. ScanBadge and FixRowStatus are Equatable, not Hashable.
        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }
    }

    static let cannedScanArgument = "--uitest-canned-scan"
    static let cannedWarningsOnlyArgument = "--uitest-canned-warnings-only"
    static let cannedFixArgument = "--uitest-canned-fix"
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
    @Published var outputFolderURL: URL? = nil
    @Published var saveNextToOriginal: Bool = false
    @Published var fixCheckedIDs: Set<UUID> = []
    @Published private(set) var isFixing: Bool = false
    @Published private(set) var isRevalidatingStale: Bool = false
    @Published private(set) var loadedManifestName: String? = nil
    @Published private(set) var fixProgressTotal: Int = 0
    @Published private(set) var fixProgressCompleted: Int = 0
    @Published private(set) var fixError: String? = nil
    @Published private(set) var lastScanDate: Date? = nil

    private let gate = VolumeReadGate()
    private var scanTask: Task<Void, Never>?
    private var scanGeneration = 0
    private var repairCoordinator = RepairCoordinator()
    private var fixTask: Task<Void, Never>?
    private var fixBatchIDs: Set<UUID> = []

    init(arguments: [String] = CommandLine.arguments) {
        if arguments.contains(Self.cannedFixArgument) {
            loadCannedFix()
        } else if arguments.contains(Self.cannedWarningsOnlyArgument) {
            loadCannedWarningsOnly()
        } else if arguments.contains(Self.cannedScanArgument) {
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
        beginFixHandoff(.errorsOnly) { $0.badge == .errors }
    }

    func fixErrorsAndWarnings() {
        beginFixHandoff(.errorsAndWarnings) { $0.badge == .errors || $0.badge == .warnings }
    }

    func fixWarningsOnly() {
        beginFixHandoff(.warningsOnly) { $0.badge == .warnings }
    }

    var currentOutputMode: OutputMode? {
        if saveNextToOriginal {
            return .saveNextToOriginal
        }
        if let url = outputFolderURL {
            return .outputFolder(rootPath: url.path)
        }
        return nil
    }

    var staleCount: Int { rows.filter { $0.fixStatus == .stale }.count }

    var missingCount: Int { rows.filter { $0.fixStatus == .missing }.count }

    var unresolvedCount: Int { rows.filter { $0.fixStatus == .unresolved }.count }

    var eligibleFixRows: [ScanRow] {
        rows.filter { $0.fixStatus.isSelectableForFix && isFixableRoute($0.recommendedRoute) }
    }

    func isFixableRoute(_ routeString: String) -> Bool {
        guard let route = RepairRoute(rawValue: routeString) else { return false }
        return route == .mkclean || route == .mkvmergeThenMkclean || route == .manual
    }

    var checkedEligibleFixRows: [ScanRow] {
        eligibleFixRows.filter { fixCheckedIDs.contains($0.id) }
    }

    var allEligibleFixChecked: Bool {
        !eligibleFixRows.isEmpty && eligibleFixRows.allSatisfy { fixCheckedIDs.contains($0.id) }
    }

    var someEligibleFixChecked: Bool {
        !allEligibleFixChecked && eligibleFixRows.contains { fixCheckedIDs.contains($0.id) }
    }

    func toggleFixCheck(for rowID: UUID) {
        if fixCheckedIDs.contains(rowID) {
            fixCheckedIDs.remove(rowID)
        } else {
            fixCheckedIDs.insert(rowID)
        }
    }

    func toggleSelectAllFix() {
        let eligibleIDs = Set(eligibleFixRows.map(\.id))
        if allEligibleFixChecked {
            fixCheckedIDs.subtract(eligibleIDs)
        } else {
            fixCheckedIDs.formUnion(eligibleIDs)
        }
    }

    var fixProgressFraction: Double {
        guard fixProgressTotal > 0 else { return 0 }
        return min(1, Double(fixProgressCompleted) / Double(fixProgressTotal))
    }

    var fixProgressLabel: String {
        let total = fixProgressTotal
        let done = fixProgressCompleted
        let percent = total > 0 ? Int((Double(done) / Double(total) * 100).rounded()) : 0
        return "\(done)/\(total) · \(percent)%"
    }

    var fixProgressVoiceOver: String {
        let total = fixProgressTotal
        let done = fixProgressCompleted
        let percent = total > 0 ? Int((Double(done) / Double(total) * 100).rounded()) : 0
        return "\(done) of \(total) files, \(percent) percent"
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

    /// Folders and `.mkv` files join the queue. A dropped manifest opens Fix Mode.
    func enqueueDrop(_ urls: [URL]) {
        if let manifestURL = urls.first(where: { $0.path.lowercased().hasSuffix(Self.jsonExportSuffix) }) {
            importManifest(from: manifestURL)
            return
        }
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
            entries: entries,
            rootPaths: roots.isEmpty ? nil : roots
        )
    }

    /// Reads a scan manifest, checks each file against disk, and opens Fix Mode.
    func importManifest(from url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let manifest = try ScanManifest.decodeJSON(data)
            let catalog = try DiagnosticCatalog.load()
            let importedRoots = manifest.rootPaths ?? []
            let imported = manifest.entries.map { entry in
                row(from: entry, roots: importedRoots, catalog: catalog)
            }
            roots = importedRoots
            toolVersions = manifest.toolVersions
            loadedManifestName = url.lastPathComponent
            fixError = nil
            rows = imported
            progressTotal = imported.count
            let checked = imported.filter { row in
                row.fixStatus == .ready
                    && (row.badge == .errors || row.badge == .warnings)
                    && isFixableRoute(row.recommendedRoute)
            }
            fixCheckedIDs = Set(checked.map(\.id))
            if let first = imported.first {
                selectedRowIDs = [first.id]
            } else {
                selectedRowIDs = []
            }
            mode = .fix
            isShowingPostScanSheet = false
            postScanNotice = nil
        } catch {
            fixError = error.localizedDescription
        }
    }

    func revalidateStale() {
        guard !isFixing, !isScanning, !isRevalidatingStale else { return }
        let ids = rows.filter { $0.fixStatus == .stale }.map(\.id)
        guard !ids.isEmpty else { return }
        guard let executable = ToolPaths.mkvalidator()?.path else {
            fixError = "mkvalidator is not in the app Helpers folder or MKVTEMPER_TOOLS_DIR."
            return
        }
        isRevalidatingStale = true
        fixError = nil
        Task { [weak self] in
            await self?.performRevalidateStale(ids: ids, executable: executable)
        }
    }

    func startFixSelected() {
        guard !isFixing, !isScanning, !isRevalidatingStale else { return }
        guard let outputMode = currentOutputMode else {
            fixError = "Choose an Output Folder or enable Save next to original."
            return
        }
        let targets = checkedEligibleFixRows
        if targets.isEmpty {
            fixError = "Select at least one eligible file to fix."
            return
        }
        fixError = nil
        isFixing = true
        fixProgressTotal = targets.count
        fixProgressCompleted = 0
        fixBatchIDs = Set(targets.map(\.id))
        let requests = targets.map { row in
            RepairRequest(
                id: row.id,
                sourceURL: row.url,
                initialRoute: RepairRoute(rawValue: row.recommendedRoute) ?? .manual,
                outputMode: outputMode,
                scanRoots: roots,
                sourceFileSize: row.fileSizeBytes
            )
        }
        fixTask = Task { [weak self] in
            guard let self else { return }
            defer { self.isFixing = false }
            await self.repairCoordinator.repair(requests) { [weak self] update in
                MainActor.assumeIsolated {
                    self?.applyRepairUpdate(update)
                }
            }
        }
    }

    func stopFix() {
        repairCoordinator.cancel()
        fixTask?.cancel()
        fixTask = nil
    }

    func exportUnresolved(to url: URL) throws {
        let unresolved = rows.filter { $0.fixStatus == .unresolved }
        let entries = unresolved.map { row in
            ScanExport.makeEntry(
                path: row.path,
                fileSizeBytes: row.fileSizeBytes,
                modifiedAt: row.modifiedAt,
                badge: row.badge,
                exitCode: row.exitCode,
                errorCodes: row.remainingErrorCodes.isEmpty ? row.errorCodes : row.remainingErrorCodes,
                warningCodes: row.remainingWarningCodes.isEmpty ? row.warningCodes : row.remainingWarningCodes,
                recommendedRoute: row.recommendedRoute
            )
        }
        let manifest = ScanExport.makeManifest(
            generatedAt: Date(),
            toolVersions: toolVersions,
            entries: entries,
            rootPaths: roots.isEmpty ? nil : roots
        )
        let data = try ScanExport.exportJSON(manifest)
        try data.write(to: url, options: .atomic)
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
        lastScanDate = Date()
        isShowingPostScanSheet = true
    }

    /// `--uitest-canned-warnings-only`: one valid file, one warning, no errors.
    func loadCannedWarningsOnly() {
        loadCannedScan()
        rows = rows.filter { $0.badge == .valid || $0.badge == .warnings }
        progressTotal = rows.count
        mode = .scan
        isShowingPostScanSheet = true
    }

    /// `--uitest-canned-fix`: ready, stale, missing, and repaired rows in Fix Mode.
    func loadCannedFix() {
        let root = "/tmp/MKVTemperUITest"
        let epoch = Date(timeIntervalSince1970: 1_700_000_000)
        roots = [root]
        intakeNotices = []
        scanError = nil
        fixError = nil
        isScanning = false
        isFixing = false
        isRevalidatingStale = false
        isRequestingExport = false
        recordedFix = nil
        selectedRowIDs = []
        fixCheckedIDs = []
        mode = .fix
        loadedManifestName = "Sample.mkvtemper-scan.json"
        outputFolderURL = URL(fileURLWithPath: "/tmp/MKVTemperUITest/Repaired")
        saveNextToOriginal = false
        toolVersions = [
            "mkvalidator": "uitest",
            "mkclean": "uitest",
            "mkvmerge": "uitest"
        ]
        let errorStatus = FixRowStatus.ready
        let staleStatus = FixRowStatus.stale
        let missingStatus = FixRowStatus.missing
        let repairedStatus = FixRowStatus.repaired
        rows = [
            cannedRow(
                id: "10000000-0000-4000-8000-000000000011",
                name: "errors.mkv",
                root: root,
                bytes: 3_145_728,
                modified: epoch,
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
                rawOutput: "ERR312: CueEntry Track # N d and timestamp N ms not found",
                fixStatus: errorStatus,
                verificationText: "Pending"
            ),
            cannedRow(
                id: "10000000-0000-4000-8000-000000000012",
                name: "stale.mkv",
                root: root,
                bytes: 2_097_152,
                modified: epoch.addingTimeInterval(60),
                badge: .errors,
                exitCode: 1,
                errorCount: 1,
                warningCount: 0,
                errorCodes: ["ERR312"],
                warningCodes: [],
                diagnostics: [],
                route: RepairRoute.mkclean.rawValue,
                rawOutput: "ERR312: CueEntry Track # N d and timestamp N ms not found",
                fixStatus: staleStatus,
                verificationText: staleStatus.verificationText()
            ),
            cannedRow(
                id: "10000000-0000-4000-8000-000000000013",
                name: "missing.mkv",
                root: root,
                bytes: 0,
                modified: epoch.addingTimeInterval(120),
                badge: .errors,
                exitCode: 1,
                errorCount: 1,
                warningCount: 0,
                errorCodes: ["ERR312"],
                warningCodes: [],
                diagnostics: [],
                route: RepairRoute.mkclean.rawValue,
                rawOutput: "missing",
                fixStatus: missingStatus,
                verificationText: missingStatus.verificationText()
            ),
            cannedRow(
                id: "10000000-0000-4000-8000-000000000014",
                name: "repaired.mkv",
                root: root,
                bytes: 4_194_304,
                modified: epoch.addingTimeInterval(180),
                badge: .valid,
                exitCode: 0,
                errorCount: 0,
                warningCount: 0,
                errorCodes: [],
                warningCodes: [],
                diagnostics: [],
                route: RepairRoute.mkclean.rawValue,
                rawOutput: "repaired",
                fixStatus: repairedStatus,
                verificationText: repairedStatus.verificationText()
            )
        ]
        progressTotal = rows.count
        fixProgressTotal = 0
        fixProgressCompleted = 0
        postScanNotice = nil
        isShowingPostScanSheet = false
        lastScanDate = Date()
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
            lastScanDate = Date()
            isShowingPostScanSheet = true
            return
        }
        toolVersions = resolvedToolVersions(catalog: catalog)

        guard let executable = ToolPaths.mkvalidator()?.path else {
            scanError = "mkvalidator is not in the app Helpers folder or MKVTEMPER_TOOLS_DIR."
            postScanNotice = scanError
            lastScanDate = Date()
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
        lastScanDate = Date()
        isShowingPostScanSheet = true
    }

    private func captureValidation(path: String, executable: String) async throws -> ValidatorCapture {
        try await gate.withPermit(for: path) {
            let before = readOnlyFileFacts(at: path)
            let result = try await RepairValidatorLaunch.run(executable: executable, inputPath: path)
            let after = readOnlyFileFacts(at: path)
            let facts = before.bytes == 0 && before.modified.timeIntervalSince1970 == 0 ? after : before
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
        rawOutput: String,
        fixStatus: FixRowStatus = .ready,
        verificationText: String? = nil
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
            rawOutput: rawOutput,
            fixStatus: fixStatus,
            verificationText: verificationText ?? fixStatus.verificationText()
        )
    }

    private func beginFixHandoff(_ recorded: RecordedFix, include: (ScanRow) -> Bool) {
        isShowingPostScanSheet = false
        recordedFix = recorded
        for index in rows.indices where rows[index].fixStatus == .ready {
            rows[index].fixStatus = .ready
            rows[index].verificationText = "Pending"
        }
        let checkedRows = rows.filter(include)
        fixCheckedIDs = Set(checkedRows.map(\.id))
        if let first = checkedRows.first {
            selectedRowIDs = [first.id]
        } else {
            selectedRowIDs = []
        }
        mode = .fix
        postScanNotice = nil
    }

    private func row(from entry: ScanManifestEntry, roots: [String], catalog: DiagnosticCatalog) -> ScanRow {
        let freshness = StalenessChecker.check(entry: entry, fileManager: .default)
        let fixStatus: FixRowStatus
        switch freshness {
        case .fresh:
            fixStatus = .ready
        case .stale:
            fixStatus = .stale
        case .missing:
            fixStatus = .missing
        }
        let badge = ScanBadge(manifestStatus: entry.status) ?? .failed
        return ScanRow(
            id: UUID(),
            url: URL(fileURLWithPath: entry.path),
            path: entry.path,
            displayPath: ScanExport.relativeDisplayPath(for: entry.path, roots: roots),
            fileSizeBytes: entry.fileSizeBytes,
            modifiedAt: entry.modifiedAt,
            badge: badge,
            exitCode: entry.exitCode,
            errorCount: entry.errorCodes.count,
            warningCount: entry.warningCodes.count,
            errorCodes: entry.errorCodes,
            warningCodes: entry.warningCodes,
            diagnostics: diagnostics(errorCodes: entry.errorCodes, warningCodes: entry.warningCodes, catalog: catalog),
            recommendedRoute: entry.recommendedRoute,
            rawOutput: (entry.errorCodes + entry.warningCodes).joined(separator: "\n"),
            fixStatus: fixStatus,
            verificationText: fixStatus.verificationText()
        )
    }

    private func diagnostics(
        errorCodes: [String],
        warningCodes: [String],
        catalog: DiagnosticCatalog
    ) -> [Diagnostic] {
        var items: [Diagnostic] = []
        func append(codes: [String], severity: DiagnosticSeverity) {
            for code in codes {
                let entry = catalog.entry(for: code)
                let offset = items.count
                items.append(
                    Diagnostic(
                        id: "\(code)-\(offset)",
                        code: code,
                        message: entry?.title ?? code,
                        severity: severity.rawValue,
                        title: entry?.title ?? "",
                        meaning: entry?.meaning ?? ""
                    )
                )
            }
        }
        append(codes: errorCodes, severity: .error)
        append(codes: warningCodes, severity: .warning)
        return items
    }

    private func performRevalidateStale(ids: [UUID], executable: String) async {
        defer { isRevalidatingStale = false }
        let catalog: DiagnosticCatalog
        do {
            catalog = try DiagnosticCatalog.load()
        } catch {
            fixError = error.localizedDescription
            return
        }
        for id in ids {
            if Task.isCancelled { return }
            guard let index = rows.firstIndex(where: { $0.id == id }) else { continue }
            let path = rows[index].path
            if !FileManager.default.fileExists(atPath: path) {
                markMissing(id)
                continue
            }
            do {
                let capture = try await captureValidation(path: path, executable: executable)
                guard !Task.isCancelled else { return }
                guard rows.contains(where: { $0.id == id }) else { continue }
                if !FileManager.default.fileExists(atPath: path) {
                    markMissing(id)
                    continue
                }
                guard let current = rows.firstIndex(where: { $0.id == id }) else { continue }
                rows[current] = rowApplying(
                    rows[current],
                    capture: capture,
                    catalog: catalog,
                    fixStatus: .ready,
                    verificationText: "Pending"
                )
            } catch {
                if Task.isCancelled { return }
                if !FileManager.default.fileExists(atPath: path) {
                    markMissing(id)
                } else if fixError == nil {
                    fixError = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                }
            }
        }
    }

    private func markMissing(_ id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].fixStatus = .missing
        rows[index].verificationText = FixRowStatus.missing.verificationText()
    }

    private func rowApplying(
        _ row: ScanRow,
        capture: ValidatorCapture,
        catalog: DiagnosticCatalog,
        fixStatus: FixRowStatus,
        verificationText: String
    ) -> ScanRow {
        let stdout = toolText(capture.standardOutput)
        let stderr = toolText(capture.standardError)
        let parsed = MKValidatorParser.parse(stdout: stdout, stderr: stderr, exitCode: capture.status)
        let badge = ScanBadge.classify(result: parsed, exitCode: capture.status)
        let advice = RepairAdvisor.advise(result: parsed, catalog: catalog)
        return ScanRow(
            id: row.id,
            url: row.url,
            path: row.path,
            displayPath: row.displayPath,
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
            rawOutput: joinedOutput(stdout: stdout, stderr: stderr),
            fixStatus: fixStatus,
            verificationText: verificationText
        )
    }

    private func applyRepairUpdate(_ update: RepairRowUpdate) {
        guard let index = rows.firstIndex(where: { $0.id == update.id }) else { return }
        rows[index].fixStatus = update.status
        rows[index].verificationText = update.verificationText
        rows[index].fixOutputPath = update.outputPath
        rows[index].fixRawLog = update.rawLog
        rows[index].fixStep = update.step
        rows[index].fixTotal = update.total
        rows[index].fixPercent = update.percent
        rows[index].remainingErrorCodes = update.remainingErrorCodes
        rows[index].remainingWarningCodes = update.remainingWarningCodes
        fixProgressCompleted = rows.reduce(into: 0) { count, row in
            if fixBatchIDs.contains(row.id), isTerminalFixStatus(row.fixStatus) {
                count += 1
            }
        }
    }

    private func isTerminalFixStatus(_ status: FixRowStatus) -> Bool {
        switch status {
        case .repaired, .unresolved, .cancelled, .failed:
            return true
        case .ready, .stale, .missing, .repairing, .revalidating:
            return false
        }
    }
}
