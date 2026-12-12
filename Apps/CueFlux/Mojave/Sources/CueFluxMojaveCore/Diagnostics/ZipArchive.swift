import Foundation

public struct ZipEntry: Equatable {
    public var name: String
    public var data: Data
    public var modified: Date

    public init(name: String, data: Data, modified: Date) {
        self.name = name
        self.data = data
        self.modified = modified
    }
}

/// Store-only ZIP (no compression, no ZIP64). Entries are small diagnostic files.
public enum ZipArchive {
    public static func data(for entries: [ZipEntry]) -> Data {
        var local = Data()
        var central = Data()
        for entry in entries {
            let nameData = Data(entry.name.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            let nameLength = UInt16(truncatingIfNeeded: nameData.count)
            let stamp = dosDateTime(from: entry.modified)
            let localOffset = UInt32(local.count)

            append(0x04034b50 as UInt32, to: &local)
            append(20 as UInt16, to: &local)
            append(0x0800 as UInt16, to: &local)
            append(0 as UInt16, to: &local)
            append(stamp.time, to: &local)
            append(stamp.date, to: &local)
            append(crc, to: &local)
            append(size, to: &local)
            append(size, to: &local)
            append(nameLength, to: &local)
            append(0 as UInt16, to: &local)
            local.append(nameData)
            local.append(entry.data)

            append(0x02014b50 as UInt32, to: &central)
            append(20 as UInt16, to: &central)
            append(20 as UInt16, to: &central)
            append(0x0800 as UInt16, to: &central)
            append(0 as UInt16, to: &central)
            append(stamp.time, to: &central)
            append(stamp.date, to: &central)
            append(crc, to: &central)
            append(size, to: &central)
            append(size, to: &central)
            append(nameLength, to: &central)
            append(0 as UInt16, to: &central)
            append(0 as UInt16, to: &central)
            append(0 as UInt16, to: &central)
            append(0 as UInt16, to: &central)
            append(0 as UInt32, to: &central)
            append(localOffset, to: &central)
            central.append(nameData)
        }

        let count = UInt16(truncatingIfNeeded: entries.count)
        var end = Data()
        append(0x06054b50 as UInt32, to: &end)
        append(0 as UInt16, to: &end)
        append(0 as UInt16, to: &end)
        append(count, to: &end)
        append(count, to: &end)
        append(UInt32(central.count), to: &end)
        append(UInt32(local.count), to: &end)
        append(0 as UInt16, to: &end)

        var archive = local
        archive.append(central)
        archive.append(end)
        return archive
    }

    public static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = table[index] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }

    private static let table: [UInt32] = {
        (0..<256).map { index in
            var value = UInt32(index)
            for _ in 0..<8 {
                if value & 1 == 1 {
                    value = 0xEDB8_8320 ^ (value >> 1)
                } else {
                    value >>= 1
                }
            }
            return value
        }
    }()

    /// DOS date and time from `modified`, in GMT.
    private static func dosDateTime(from date: Date) -> (time: UInt16, date: UInt16) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? TimeZone(identifier: "GMT") ?? calendar.timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = UInt16(max(0, (parts.year ?? 1980) - 1980))
        let month = UInt16(parts.month ?? 1)
        let day = UInt16(parts.day ?? 1)
        let hour = UInt16(parts.hour ?? 0)
        let minute = UInt16(parts.minute ?? 0)
        let second = UInt16((parts.second ?? 0) / 2)
        let time = (hour << 11) | (minute << 5) | second
        let dosDate = (year << 9) | (month << 5) | day
        return (time, dosDate)
    }

    private static func append(_ value: UInt16, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private static func append(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }
}
