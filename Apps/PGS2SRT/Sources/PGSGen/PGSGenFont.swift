import Foundation

/// One indexed subtitle bitmap. Index 0 is transparent. Other indexes are `PGSGenPalette`.
struct PGSGenBitmap: Equatable, Sendable {
    var width: Int
    var height: Int
    var indices: [UInt8]
}

/// Draws a cue with the built-in PT Sans bitmaps.
///
/// Glyphs are already stored at 4×. This type adds a round outline, box-downsamples
/// each 4×4 block to one pixel, and picks the nearest palette entry.
enum PGSGenFont {
    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [String: PGSGenBitmap] = [:]

        func bitmap(for key: String) -> PGSGenBitmap? {
            lock.lock()
            defer { lock.unlock() }
            return storage[key]
        }

        func store(_ bitmap: PGSGenBitmap, for key: String) {
            lock.lock()
            defer { lock.unlock() }
            storage[key] = bitmap
        }
    }

    private static let cache = Cache()

    static func render(_ lines: [String]) throws -> PGSGenBitmap {
        let key = lines.joined(separator: "\n")
        if let cached = cache.bitmap(for: key) {
            return cached
        }
        let bitmap = try draw(lines)
        cache.store(bitmap, for: key)
        return bitmap
    }

    private static func draw(_ lines: [String]) throws -> PGSGenBitmap {
        var rendered: [PGSGenBitmap] = []
        rendered.reserveCapacity(lines.count)
        for line in lines {
            let bitmap = try renderLine(line)
            if bitmap.width > PGSGenOptions.maxLineWidth {
                throw PGSGenError.usage(
                    "Line \"\(line)\" would render wider than 1,200 px (\(bitmap.width) px)."
                )
            }
            rendered.append(bitmap)
        }

        let width = rendered.map(\.width).max() ?? 0
        let gap = PGSGenFontData.lineGap / PGSGenFontData.pixelScale
        let height = rendered.reduce(0) { $0 + $1.height } + gap * max(rendered.count - 1, 0)
        if width == 0 || height == 0 {
            let name = lines.joined(separator: " / ")
            throw PGSGenError.generation("Line \"\(name)\" has no visible pixels.")
        }

        var indices = [UInt8](repeating: 0, count: width * height)
        var y = 0
        for (offset, line) in rendered.enumerated() {
            let x = (width - line.width) / 2
            for row in 0..<line.height {
                let source = row * line.width
                let destination = (y + row) * width + x
                for column in 0..<line.width {
                    indices[destination + column] = line.indices[source + column]
                }
            }
            y += line.height
            if offset + 1 < rendered.count {
                y += gap
            }
        }
        return PGSGenBitmap(width: width, height: height, indices: indices)
    }

    private static func renderLine(_ line: String) throws -> PGSGenBitmap {
        let placed = try layout(line)
        var minX = Int.max
        var minY = Int.max
        var maxX = Int.min
        var maxY = Int.min
        var inkCount = 0
        for glyph in placed {
            ink(glyph.index, originX: glyph.originX, baseline: 0) { x, y in
                inkCount += 1
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }
        if inkCount == 0 {
            throw PGSGenError.generation("Line \"\(line)\" has no visible pixels.")
        }

        let radius = PGSGenFontData.outlineRadius
        minX -= radius
        minY -= radius
        maxX += radius
        maxY += radius
        let rawWidth = maxX - minX + 1
        let rawHeight = maxY - minY + 1
        let width = (rawWidth + 3) & ~3
        let height = (rawHeight + 3) & ~3
        var mask = [UInt8](repeating: 0, count: width * height)

        for glyph in placed {
            ink(glyph.index, originX: glyph.originX, baseline: 0) { x, y in
                mask[(y - minY) * width + (x - minX)] = 2
            }
        }
        dilateOutline(&mask, width: width, height: height)
        var bitmap = downsample(mask, width: width, height: height)
        // Lines with no descender land at 47 px. One transparent row brings
        // every line into the 48–62 px band without changing the ink.
        if bitmap.height < 48 {
            let extra = 48 - bitmap.height
            bitmap.indices.append(contentsOf: repeatElement(0, count: extra * bitmap.width))
            bitmap.height += extra
        }
        return bitmap
    }

    private struct PlacedGlyph {
        var index: Int
        var originX: Int
    }

    private static func layout(_ line: String) throws -> [PlacedGlyph] {
        var placed: [PlacedGlyph] = []
        placed.reserveCapacity(line.count)
        var pen = 0
        var previous: Int?
        for scalar in line.unicodeScalars {
            let code = Int(scalar.value)
            if code < PGSGenFontData.firstCode || code >= PGSGenFontData.firstCode + PGSGenFontData.glyphCount {
                throw PGSGenError.usage("Line \"\(line)\" contains a character that is not printable ASCII.")
            }
            let index = code - PGSGenFontData.firstCode
            if let previous {
                pen += kern(left: previous, right: code)
            }
            placed.append(PlacedGlyph(index: index, originX: pen + PGSGenFontData.bearingX[index]))
            pen += PGSGenFontData.advances[index]
            previous = code
        }
        return placed
    }

    private static func kern(left: Int, right: Int) -> Int {
        let key = (left - PGSGenFontData.firstCode) * PGSGenFontData.glyphCount + (right - PGSGenFontData.firstCode)
        let keys = PGSGenFontData.kernKeys
        var low = 0
        var high = keys.count
        while low < high {
            let mid = (low + high) / 2
            if keys[mid] < key {
                low = mid + 1
            } else {
                high = mid
            }
        }
        if low < keys.count && keys[low] == key {
            return PGSGenFontData.kernValues[low]
        }
        return 0
    }

    private static func ink(_ index: Int, originX: Int, baseline: Int, body: (Int, Int) -> Void) {
        let glyphWidth = PGSGenFontData.widths[index]
        let glyphHeight = PGSGenFontData.heights[index]
        if glyphWidth == 0 || glyphHeight == 0 {
            return
        }
        let rowBytes = (glyphWidth + 7) / 8
        let start = PGSGenFontData.bitOffsets[index]
        let top = PGSGenFontData.top[index]
        let bits = PGSGenFontData.bits
        for y in 0..<glyphHeight {
            let row = start + y * rowBytes
            for x in 0..<glyphWidth {
                let byte = bits[row + x / 8]
                if byte & (0x80 >> (x % 8)) != 0 {
                    body(originX + x, baseline + top + y)
                }
            }
        }
    }

    /// Square outline. A round stamp is the same color after the 4× downsample,
    /// and this pass stays fast in an unoptimized test build.
    private static func dilateOutline(_ mask: inout [UInt8], width: Int, height: Int) {
        let radius = PGSGenFontData.outlineRadius
        var horizontal = [UInt8](repeating: 0, count: mask.count)
        for y in 0..<height {
            let row = y * width
            var last = -radius - 1
            for x in 0..<width {
                if mask[row + x] == 2 {
                    last = x
                }
                if x - last <= radius {
                    horizontal[row + x] = 1
                }
            }
            last = width + radius
            for x in stride(from: width - 1, through: 0, by: -1) {
                if mask[row + x] == 2 {
                    last = x
                }
                if last - x <= radius {
                    horizontal[row + x] = 1
                }
            }
        }
        for x in 0..<width {
            var last = -radius - 1
            for y in 0..<height {
                let index = y * width + x
                if horizontal[index] == 1 {
                    last = y
                }
                if y - last <= radius && mask[index] == 0 {
                    mask[index] = 1
                }
            }
            last = height + radius
            for y in stride(from: height - 1, through: 0, by: -1) {
                let index = y * width + x
                if horizontal[index] == 1 {
                    last = y
                }
                if last - y <= radius && mask[index] == 0 {
                    mask[index] = 1
                }
            }
        }
    }

    private static func downsample(_ mask: [UInt8], width: Int, height: Int) -> PGSGenBitmap {
        let scale = PGSGenFontData.pixelScale
        let outWidth = width / scale
        let outHeight = height / scale
        var indices = [UInt8](repeating: 0, count: outWidth * outHeight)
        for y in 0..<outHeight {
            for x in 0..<outWidth {
                var red = 0
                var green = 0
                var blue = 0
                var alpha = 0
                let originY = y * scale
                let originX = x * scale
                for dy in 0..<scale {
                    let row = (originY + dy) * width
                    for dx in 0..<scale {
                        switch mask[row + originX + dx] {
                        case 2:
                            red += 255
                            green += 255
                            blue += 255
                            alpha += 255
                        case 1:
                            alpha += 255
                        default:
                            break
                        }
                    }
                }
                let samples = scale * scale
                indices[y * outWidth + x] = PGSGenPalette.nearest(
                    (red + samples / 2) / samples,
                    (green + samples / 2) / samples,
                    (blue + samples / 2) / samples,
                    (alpha + samples / 2) / samples
                )
            }
        }
        return PGSGenBitmap(width: outWidth, height: outHeight, indices: indices)
    }
}
