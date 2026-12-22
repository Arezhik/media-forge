import Foundation

public struct ScanManifestEntry: Codable, Equatable {
    public var path: String
    public var fileSizeBytes: Int64
    public var modifiedAt: Date
    public var status: String
    public var exitCode: Int
    public var errorCodes: [String]
    public var warningCodes: [String]
    public var recommendedRoute: String

    public init(
        path: String,
        fileSizeBytes: Int64,
        modifiedAt: Date,
        status: String,
        exitCode: Int,
        errorCodes: [String],
        warningCodes: [String],
        recommendedRoute: String
    ) {
        self.path = path
        self.fileSizeBytes = fileSizeBytes
        self.modifiedAt = modifiedAt
        self.status = status
        self.exitCode = exitCode
        self.errorCodes = errorCodes
        self.warningCodes = warningCodes
        self.recommendedRoute = recommendedRoute
    }
}

public struct ScanManifest: Codable, Equatable {
    public var schemaVersion: Int
    public var generatedAt: Date
    public var toolVersions: [String: String]
    public var entries: [ScanManifestEntry]
    /// Scan roots. Nil when the document omitted the key, including older manifests.
    public var rootPaths: [String]?

    public init(
        schemaVersion: Int = 1,
        generatedAt: Date,
        toolVersions: [String: String],
        entries: [ScanManifestEntry],
        rootPaths: [String]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.toolVersions = toolVersions
        self.entries = entries
        self.rootPaths = rootPaths
    }

    /// ISO-8601 UTC, sorted keys, pretty-printed JSON.
    public static func encodeJSON(_ manifest: ScanManifest) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .formatted(utcFormatter())
        var data = try encoder.encode(manifest)
        if data.last != 0x0A {
            data.append(0x0A)
        }
        return data
    }

    public static func decodeJSON(_ data: Data) throws -> ScanManifest {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .formatted(utcFormatter())
        return try decoder.decode(ScanManifest.self, from: data)
    }

    /// RFC 4180 text. Fields that contain a comma, quote, or line break are quoted.
    public static func exportCSV(_ manifest: ScanManifest) -> String {
        var rows: [String] = []
        rows.append(
            [
                "path",
                "fileSizeBytes",
                "modifiedAt",
                "status",
                "exitCode",
                "errorCodes",
                "warningCodes",
                "recommendedRoute",
            ].joined(separator: ",")
        )
        let dates = utcFormatter()
        for entry in manifest.entries {
            let fields = [
                entry.path,
                String(entry.fileSizeBytes),
                dates.string(from: entry.modifiedAt),
                entry.status,
                String(entry.exitCode),
                entry.errorCodes.joined(separator: ";"),
                entry.warningCodes.joined(separator: ";"),
                entry.recommendedRoute,
            ]
            rows.append(fields.map(csvField).joined(separator: ","))
        }
        return rows.joined(separator: "\r\n") + "\r\n"
    }

    static func utcFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return formatter
    }

    private static func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
