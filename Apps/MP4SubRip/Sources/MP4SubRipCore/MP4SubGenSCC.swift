import Foundation

/// Scenarist SCC for discrete EIA-608 pop-on captions.
///
/// Each cue is resumed, the non-displayed buffer is erased, then one PAC and
/// an odd-parity character pair stream are written per line. EOC paints the
/// cue and replaces whatever was on screen. A single EDM at the end clears
/// the last cue. EIA-608's basic set is uppercase, so letters are folded up.
enum MP4SubGenSCC {
    /// PAC data bytes without parity, rows 1...15. Row 14 is `(0x14, 0x40)`
    /// and row 15 is `(0x14, 0x60)`, which become `9440` and `94E0`.
    static let rowBytes: [(UInt8, UInt8)] = [
        (0x11, 0x40), (0x11, 0x60), (0x12, 0x40), (0x12, 0x60),
        (0x15, 0x40), (0x15, 0x60), (0x16, 0x40), (0x16, 0x60),
        (0x17, 0x40), (0x17, 0x60), (0x10, 0x40), (0x13, 0x40),
        (0x13, 0x60), (0x14, 0x40), (0x14, 0x60)
    ]

    static let maxColumns = 32
    static let maxRows = 15

    static func document(cues: [MP4SubGenCue], holdSeconds: Int) throws -> String {
        var lines = ["Scenarist_SCC V1.0", ""]
        for (index, cue) in cues.enumerated() {
            let words = try captionWords(cue)
            lines.append("\(timecode(index * holdSeconds))\t\(words.joined(separator: " "))")
            lines.append("")
        }
        let clear = doubled(0x14, 0x2C)
        lines.append("\(timecode(cues.count * holdSeconds))\t\(clear)")
        lines.append("")
        return lines.joined(separator: "\n")
    }

    /// `9440` for row 14, `94E0` for row 15. `row` is 1-based.
    static func pacWord(row: Int) -> String {
        let bytes = rowBytes[row - 1]
        return word(bytes.0, bytes.1)
    }

    /// Sets bit 7 when the low 7 bits have an even number of 1s (odd parity).
    static func withParity(_ byte: UInt8) -> UInt8 {
        let low = byte & 0x7F
        var bits = 0
        var value = low
        while value != 0 {
            bits += Int(value & 1)
            value >>= 1
        }
        if bits & 1 == 0 {
            return low | 0x80
        }
        return low
    }

    private static func captionWords(_ cue: MP4SubGenCue) throws -> [String] {
        if cue.lines.count < 2 {
            throw MP4SubGenError.usage("Each cue needs at least two lines.")
        }
        if cue.lines.count > maxRows {
            throw MP4SubGenError.usage("A c608 cue can have at most \(maxRows) lines.")
        }
        var words: [String] = []
        words.append(contentsOf: splitDoubled(0x14, 0x20)) // RCL
        words.append(contentsOf: splitDoubled(0x14, 0x2E)) // ENM
        let firstRow = maxRows - cue.lines.count + 1
        for (offset, line) in cue.lines.enumerated() {
            words.append(contentsOf: splitDoubled(rowBytes[firstRow + offset - 1]))
            words.append(contentsOf: try characterWords(line))
        }
        words.append(contentsOf: splitDoubled(0x14, 0x2F)) // EOC
        return words
    }

    private static func characterWords(_ line: String) throws -> [String] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(line.unicodeScalars.count)
        for scalar in line.unicodeScalars {
            guard let byte = basicByte(scalar) else {
                throw MP4SubGenError.usage(
                    "c608 text must be EIA-608 basic characters. \"\(line)\" is not."
                )
            }
            bytes.append(byte)
        }
        if bytes.isEmpty {
            throw MP4SubGenError.usage("A cue line is empty.")
        }
        if bytes.count > maxColumns {
            throw MP4SubGenError.usage("A c608 line must be \(maxColumns) characters or fewer.")
        }
        if bytes.count % 2 == 1 {
            bytes.append(0x00)
        }
        var words: [String] = []
        var index = 0
        while index < bytes.count {
            words.append(word(bytes[index], bytes[index + 1]))
            index += 2
        }
        return words
    }

    /// Basic North American set, folded to uppercase. Values are still without parity.
    static func basicByte(_ scalar: Unicode.Scalar) -> UInt8? {
        var value = scalar.value
        if (97...122).contains(value) {
            value -= 32
        }
        guard (0x20...0x5F).contains(value) else { return nil }
        return UInt8(value)
    }

    private static func doubled(_ first: UInt8, _ second: UInt8) -> String {
        let text = word(first, second)
        return "\(text) \(text)"
    }

    private static func splitDoubled(_ first: UInt8, _ second: UInt8) -> [String] {
        let text = word(first, second)
        return [text, text]
    }

    private static func splitDoubled(_ bytes: (UInt8, UInt8)) -> [String] {
        splitDoubled(bytes.0, bytes.1)
    }

    private static func word(_ first: UInt8, _ second: UInt8) -> String {
        hex(withParity(first)) + hex(withParity(second))
    }

    private static func hex(_ byte: UInt8) -> String {
        let digits = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D", "E", "F"]
        return digits[Int(byte >> 4)] + digits[Int(byte & 0x0F)]
    }

    private static func timecode(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped / 60) % 60
        let secs = clamped % 60
        return String(format: "%02d:%02d:%02d:00", hours, minutes, secs)
    }
}
