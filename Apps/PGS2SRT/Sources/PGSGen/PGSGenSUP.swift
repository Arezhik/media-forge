import Foundation
import PGSCore

/// Fixed 16-color grayscale ramp. The same table is written into every show.
enum PGSGenPalette {
    struct Entry: Equatable, Sendable {
        var y: UInt8
        var cr: UInt8
        var cb: UInt8
        var a: UInt8
    }

    static let entries: [Entry] = [
        Entry(y: 16, cr: 128, cb: 128, a: 0),
        Entry(y: 16, cr: 128, cb: 128, a: 64),
        Entry(y: 16, cr: 128, cb: 128, a: 128),
        Entry(y: 16, cr: 128, cb: 128, a: 191),
        Entry(y: 16, cr: 128, cb: 128, a: 255),
        Entry(y: 48, cr: 128, cb: 128, a: 255),
        Entry(y: 80, cr: 128, cb: 128, a: 255),
        Entry(y: 112, cr: 128, cb: 128, a: 255),
        Entry(y: 144, cr: 128, cb: 128, a: 255),
        Entry(y: 176, cr: 128, cb: 128, a: 255),
        Entry(y: 207, cr: 128, cb: 128, a: 255),
        Entry(y: 235, cr: 128, cb: 128, a: 64),
        Entry(y: 235, cr: 128, cb: 128, a: 128),
        Entry(y: 235, cr: 128, cb: 128, a: 191),
        Entry(y: 235, cr: 128, cb: 128, a: 255),
        Entry(y: 128, cr: 128, cb: 128, a: 128),
    ]

    private struct RGBA {
        var r: Int
        var g: Int
        var b: Int
        var a: Int
    }

    /// Limited-range BT.709, matching `ColorConversion` for a 1080-tall plane.
    private static let rgbaEntries: [RGBA] = entries.map { entry in
        let color = limitedRGBA(y: entry.y, cr: entry.cr, cb: entry.cb, a: entry.a)
        return RGBA(r: Int(color.0), g: Int(color.1), b: Int(color.2), a: Int(color.3))
    }

    static func nearest(_ red: Int, _ green: Int, _ blue: Int, _ alpha: Int) -> UInt8 {
        var best = 0
        var bestDistance = Int.max
        for (index, entry) in rgbaEntries.enumerated() {
            let dr = red - entry.r
            let dg = green - entry.g
            let db = blue - entry.b
            let da = alpha - entry.a
            let distance = dr * dr + dg * dg + db * db + da * da
            if distance < bestDistance {
                bestDistance = distance
                best = index
            }
        }
        return UInt8(best)
    }

    static func rgba(indices: [UInt8], width: Int, height: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for (offset, index) in indices.enumerated() {
            let entry = rgbaEntries[Int(index)]
            let pixel = offset * 4
            bytes[pixel] = UInt8(entry.r)
            bytes[pixel + 1] = UInt8(entry.g)
            bytes[pixel + 2] = UInt8(entry.b)
            bytes[pixel + 3] = UInt8(entry.a)
        }
        return bytes
    }

    private static func limitedRGBA(y: UInt8, cr: UInt8, cb: UInt8, a: UInt8) -> (UInt8, UInt8, UInt8, UInt8) {
        let luma = Double(Int(y) - 16)
        let cbValue = Double(Int(cb) - 128)
        let crValue = Double(Int(cr) - 128)
        let y1 = luma * 1.164383562
        let red = y1 + 1.792741071 * crValue
        let green = y1 - 0.5329093286 * crValue - 0.2132486143 * cbValue
        let blue = y1 + 2.112401786 * cbValue
        return (quantize(red), quantize(green), quantize(blue), a)
    }

    private static func quantize(_ value: Double) -> UInt8 {
        var adjusted = value
        if adjusted > 254.0 {
            adjusted += 0.35
        }
        let rounded: Int
        if adjusted >= 0 {
            rounded = Int(adjusted + 0.5)
        } else {
            rounded = Int(adjusted - 0.5)
        }
        if rounded < 0 { return 0 }
        if rounded > 255 { return 255 }
        return UInt8(rounded)
    }
}

/// 23.976 fps timestamps. `PTS = round(frame * 90000 * 1001 / 24000)`.
public enum PGSGenTiming {
    public static let firstFrame = 24

    public static func showFrame(index: Int, hold: Int, gap: Int) -> Int {
        firstFrame + index * (hold + gap)
    }

    public static func pts(frame: Int) -> UInt32 {
        let numerator = UInt64(frame) * 15_015
        return UInt32((numerator + 2) / 4)
    }
}

/// Padded retail PGS run-length coding. Each line ends in `00 00`, and an odd
/// line is followed by `00` so the next line starts on a 16-bit boundary.
enum PGSGenRLE {
    static func encode(pixels: [UInt8], width: Int, height: Int) -> Data {
        var output = Data()
        for y in 0..<height {
            let lineStart = output.count
            var x = 0
            let row = y * width
            while x < width {
                let color = pixels[row + x]
                var length = 1
                while x + length < width && pixels[row + x + length] == color && length < 0x3FFF {
                    length += 1
                }
                appendRun(&output, color: color, length: length)
                x += length
            }
            output.append(0)
            output.append(0)
            if (output.count - lineStart) % 2 == 1 {
                output.append(0)
            }
        }
        return output
    }

    private static func appendRun(_ output: inout Data, color: UInt8, length: Int) {
        if color != 0 && length <= 2 {
            output.append(color)
            if length == 2 {
                output.append(color)
            }
            return
        }
        if color == 0 && length < 0x40 {
            output.append(0)
            output.append(UInt8(length))
            return
        }
        if color == 0 {
            output.append(0)
            output.append(UInt8(0x40 | (length >> 8)))
            output.append(UInt8(length & 0xFF))
            return
        }
        if length < 0x40 {
            output.append(0)
            output.append(UInt8(0x80 | length))
            output.append(color)
            return
        }
        output.append(0)
        output.append(UInt8(0xC0 | (length >> 8)))
        output.append(UInt8(length & 0xFF))
        output.append(color)
    }
}

/// One generated subtitle and where its bitmap sits on the 1920×1080 plane.
public struct PGSGenPlacedCue: Equatable, Sendable {
    public var text: PGSGenCueText
    public var startPTS: UInt32
    public var endPTS: UInt32
    public var originX: Int
    public var originY: Int
    public var width: Int
    public var height: Int
    public var indices: [UInt8]

    /// Straight RGBA the decoder produces for these indexes on a 1080-tall plane.
    public func previewRGBA() -> [UInt8] {
        PGSGenPalette.rgba(indices: indices, width: width, height: height)
    }
}

/// A `.sup` and the `.srt` that names the same cues.
public struct PGSGenDocument: Equatable, Sendable {
    public var sup: Data
    public var srt: String
    public var cues: [PGSGenPlacedCue]
}

/// Builds synthetic `.sup` and `.srt` bytes. `write` is what the `pgsgen` command calls.
public enum PGSGen {
    public static func make(_ options: PGSGenOptions) throws -> PGSGenDocument {
        try options.validateForGeneration()
        try PGSGenScript.validateBuiltin()
        let script: [PGSGenCueText]
        if let linesPath = options.linesPath {
            script = try PGSGenScript.load(path: linesPath)
        } else {
            script = PGSGenScript.builtin
        }
        let selected = try PGSGenScript.cues(count: options.cues, from: script, seed: options.seed)

        var sup = Data()
        var placed: [PGSGenPlacedCue] = []
        var srtCues: [SRTCue] = []
        placed.reserveCapacity(selected.count)
        srtCues.reserveCapacity(selected.count)
        var compositionNumber: UInt16 = 0

        for (index, text) in selected.enumerated() {
            let bitmap = try PGSGenFont.render(text.lines)
            let showFrame = PGSGenTiming.showFrame(index: index, hold: options.hold, gap: options.gap)
            let clearFrame = showFrame + options.hold
            let startPTS = PGSGenTiming.pts(frame: showFrame)
            let endPTS = PGSGenTiming.pts(frame: clearFrame)
            let originX = (PGSGenOptions.planeWidth - bitmap.width) / 2
            let originY: Int
            switch options.position {
            case .bottom:
                originY = PGSGenOptions.planeHeight - options.margin - bitmap.height
            case .top:
                originY = PGSGenOptions.topY
            }
            if originX < 0 || originY < 0
                || originX + bitmap.width > PGSGenOptions.planeWidth
                || originY + bitmap.height > PGSGenOptions.planeHeight {
                throw PGSGenError.generation(
                    "Cue \(index + 1) (\"\(text.srtBody)\") does not fit on the 1920×1080 plane."
                )
            }
            let rle = PGSGenRLE.encode(pixels: bitmap.indices, width: bitmap.width, height: bitmap.height)
            let payloadCount = 11 + rle.count
            if payloadCount > PGSGenOptions.maxODSBytes {
                throw PGSGenError.generation(
                    "Cue \(index + 1) (\"\(text.srtBody)\") object is larger than 65,535 bytes."
                )
            }
            appendShow(
                &sup,
                pts: startPTS,
                compositionNumber: compositionNumber,
                x: originX,
                y: originY,
                width: bitmap.width,
                height: bitmap.height,
                rle: rle
            )
            compositionNumber += 1
            appendClear(
                &sup,
                pts: endPTS,
                compositionNumber: compositionNumber,
                x: originX,
                y: originY,
                width: bitmap.width,
                height: bitmap.height
            )
            compositionNumber += 1
            placed.append(PGSGenPlacedCue(
                text: text,
                startPTS: startPTS,
                endPTS: endPTS,
                originX: originX,
                originY: originY,
                width: bitmap.width,
                height: bitmap.height,
                indices: bitmap.indices
            ))
            srtCues.append(SRTCue(startPTS: startPTS, endPTS: endPTS, text: text.srtBody))
        }

        let srt = try SRTWriter().write(srtCues)
        return PGSGenDocument(sup: sup, srt: srt, cues: placed)
    }

    /// Writes the `.sup` and the `.srt` beside it. A failure writes neither success
    /// nor, on a usage or generation error, either file.
    public static func write(_ options: PGSGenOptions) throws {
        try options.validate()
        let document = try make(options)
        let supURL = URL(fileURLWithPath: options.outputPath)
        let srtPath = PGSGenScript.sidecarSRTPath(for: options.outputPath)
        let srtURL = URL(fileURLWithPath: srtPath)
        do {
            try document.sup.write(to: supURL, options: .atomic)
        } catch {
            throw PGSGenError.io("Could not write \(options.outputPath): \(error.localizedDescription)")
        }
        do {
            try Data(document.srt.utf8).write(to: srtURL, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: supURL)
            throw PGSGenError.io("Could not write \(srtPath): \(error.localizedDescription)")
        }
    }

    private static func appendShow(
        _ data: inout Data,
        pts: UInt32,
        compositionNumber: UInt16,
        x: Int,
        y: Int,
        width: Int,
        height: Int,
        rle: Data
    ) {
        var objects = Data()
        appendU16(&objects, 0)
        objects.append(0)
        objects.append(0)
        appendU16(&objects, x)
        appendU16(&objects, y)
        segment(
            &data,
            pts: pts,
            type: 0x16,
            payload: pcs(
                compositionNumber: compositionNumber,
                state: 0x80,
                objectCount: 1,
                objects: objects
            )
        )
        segment(&data, pts: pts, type: 0x17, payload: window(x: x, y: y, width: width, height: height))
        segment(&data, pts: pts, type: 0x14, payload: palette())
        segment(&data, pts: pts, type: 0x15, payload: ods(width: width, height: height, rle: rle))
        segment(&data, pts: pts, type: 0x80, payload: Data())
    }

    private static func appendClear(
        _ data: inout Data,
        pts: UInt32,
        compositionNumber: UInt16,
        x: Int,
        y: Int,
        width: Int,
        height: Int
    ) {
        segment(
            &data,
            pts: pts,
            type: 0x16,
            payload: pcs(
                compositionNumber: compositionNumber,
                state: 0x00,
                objectCount: 0,
                objects: Data()
            )
        )
        segment(&data, pts: pts, type: 0x17, payload: window(x: x, y: y, width: width, height: height))
        segment(&data, pts: pts, type: 0x80, payload: Data())
    }

    private static func pcs(
        compositionNumber: UInt16,
        state: UInt8,
        objectCount: UInt8,
        objects: Data
    ) -> Data {
        var payload = Data()
        appendU16(&payload, PGSGenOptions.planeWidth)
        appendU16(&payload, PGSGenOptions.planeHeight)
        payload.append(0x10)
        appendU16(&payload, Int(compositionNumber))
        payload.append(state)
        payload.append(0)
        payload.append(0)
        payload.append(objectCount)
        payload.append(objects)
        return payload
    }

    private static func window(x: Int, y: Int, width: Int, height: Int) -> Data {
        var payload = Data()
        payload.append(1)
        payload.append(0)
        appendU16(&payload, x)
        appendU16(&payload, y)
        appendU16(&payload, width)
        appendU16(&payload, height)
        return payload
    }

    private static func palette() -> Data {
        var payload = Data([0, 0])
        for (index, entry) in PGSGenPalette.entries.enumerated() {
            payload.append(UInt8(index))
            payload.append(entry.y)
            payload.append(entry.cr)
            payload.append(entry.cb)
            payload.append(entry.a)
        }
        return payload
    }

    private static func ods(width: Int, height: Int, rle: Data) -> Data {
        var payload = Data()
        appendU16(&payload, 0)
        payload.append(0)
        payload.append(0xC0)
        let declared = rle.count + 4
        payload.append(UInt8((declared >> 16) & 0xFF))
        payload.append(UInt8((declared >> 8) & 0xFF))
        payload.append(UInt8(declared & 0xFF))
        appendU16(&payload, width)
        appendU16(&payload, height)
        payload.append(rle)
        return payload
    }

    private static func segment(_ data: inout Data, pts: UInt32, type: UInt8, payload: Data) {
        data.append(0x50)
        data.append(0x47)
        appendU32(&data, pts)
        appendU32(&data, 0)
        data.append(type)
        data.append(UInt8((payload.count >> 8) & 0xFF))
        data.append(UInt8(payload.count & 0xFF))
        data.append(payload)
    }

    private static func appendU16(_ data: inout Data, _ value: Int) {
        let unsigned = UInt16(value)
        data.append(UInt8(unsigned >> 8))
        data.append(UInt8(unsigned & 0xFF))
    }

    private static func appendU32(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8((value >> 24) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }
}
