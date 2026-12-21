import Foundation

public enum DiagnosticSeverity: String, Codable, Equatable {
    case error
    case warning
}

public enum RepairRoute: String, Codable, Equatable {
    case mkclean
    case mkvmergeThenMkclean = "mkvmerge_then_mkclean"
    case manual
    case ignore
}

public struct DiagnosticCodeEntry: Codable, Equatable {
    public let code: String
    public let title: String
    public let meaning: String
    public let severity: DiagnosticSeverity
    public let route: RepairRoute

    public init(
        code: String,
        title: String,
        meaning: String,
        severity: DiagnosticSeverity,
        route: RepairRoute
    ) {
        self.code = code
        self.title = title
        self.meaning = meaning
        self.severity = severity
        self.route = route
    }
}

public enum DiagnosticCatalogError: Error, Equatable {
    case missingResource
}

public struct DiagnosticCatalog: Equatable {
    public let schemaVersion: Int
    public let mkvalidatorCommit: String
    public let upstreamBaseline: String
    public let allEntries: [DiagnosticCodeEntry]

    private let byCode: [String: DiagnosticCodeEntry]

    public init(
        schemaVersion: Int,
        mkvalidatorCommit: String,
        upstreamBaseline: String,
        entries: [DiagnosticCodeEntry]
    ) {
        self.schemaVersion = schemaVersion
        self.mkvalidatorCommit = mkvalidatorCommit
        self.upstreamBaseline = upstreamBaseline
        self.allEntries = entries
        var index: [String: DiagnosticCodeEntry] = [:]
        for entry in entries {
            index[entry.code] = entry
        }
        self.byCode = index
    }

    public func entry(for code: String) -> DiagnosticCodeEntry? {
        if let found = byCode[code] {
            return found
        }
        return byCode[code.uppercased()]
    }

    public static func load() throws -> DiagnosticCatalog {
        guard let url = Bundle.module.url(forResource: "diagnostic-codes", withExtension: "json") else {
            throw DiagnosticCatalogError.missingResource
        }
        let data = try Data(contentsOf: url)
        return try load(from: data)
    }

    public static func load(from data: Data) throws -> DiagnosticCatalog {
        let file = try JSONDecoder().decode(CatalogFile.self, from: data)
        return DiagnosticCatalog(
            schemaVersion: file.schemaVersion,
            mkvalidatorCommit: file.mkvalidatorCommit,
            upstreamBaseline: file.upstreamBaseline,
            entries: file.codes
        )
    }
}

private struct CatalogFile: Codable {
    let schemaVersion: Int
    let mkvalidatorCommit: String
    let upstreamBaseline: String
    let codes: [DiagnosticCodeEntry]
}
