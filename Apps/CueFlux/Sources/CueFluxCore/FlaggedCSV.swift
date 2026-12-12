import Foundation

/// RFC 4180 CSV of flagged scan results, with a UTF-8 BOM on the data form.
public enum FlaggedCSV {
    public static let header = "Name,Folder,Size,Cues,Detail"

    /// Header plus one CRLF-terminated row per flagged file, in the order given.
    public static func text(for files: [ScannedFile]) -> String {
        var lines = [header]
        for file in files where file.status.isFlagged {
            let row = [
                field(file.name),
                field(file.relativeFolder),
                String(file.size),
                field(file.status.word),
                field(file.status.reasonText ?? ""),
            ].joined(separator: ",")
            lines.append(row)
        }
        return lines.map { $0 + "\r\n" }.joined()
    }

    /// UTF-8 BOM followed by `text(for:)`.
    public static func data(for files: [ScannedFile]) -> Data {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(text(for: files).utf8))
        return data
    }

    /// Quotes a field per RFC 4180 when it contains a comma, quote, CR, or LF.
    public static func field(_ value: String) -> String {
        let needsQuotes = value.contains(",")
            || value.contains("\"")
            || value.contains("\r")
            || value.contains("\n")
        if needsQuotes {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    /// `CueFlux flagged – <folder> – <yyyy-MM-dd>.csv` in the given time zone.
    public static func defaultFileName(folderName: String, date: Date, timeZone: TimeZone = .current) -> String {
        var folder = folderName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        if folder.isEmpty {
            folder = "Folder"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = timeZone
        let day = formatter.string(from: date)
        return "CueFlux flagged – \(folder) – \(day).csv"
    }
}
