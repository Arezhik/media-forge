import Foundation

/// Decides whether an empty first OCR pass should run once more, and builds that image.
///
/// The second pass is a fixed 2× nearest-neighbor enlargement plus a 10-pixel border.
/// Those numbers are not settings. Ink detection uses alpha >= 1, so a faint pixel still counts.
public struct OCRRetryPolicy: Equatable, Sendable {
    public static let scale = 2
    public static let padding = 10

    public var isEnabled: Bool

    public init(isEnabled: Bool = true) {
        self.isEnabled = isEnabled
    }

    /// True when any pixel has alpha >= 1. A fully transparent bitmap is not worth a second pass.
    public static func hasVisiblePixels(_ image: SubtitleImage) -> Bool {
        let bytes = image.rgba
        var offset = 3
        while offset < bytes.count {
            if bytes[offset] >= 1 {
                return true
            }
            offset += 4
        }
        return false
    }

    /// Retry only when the policy is on, the first pass has no text, and the bitmap is not empty.
    public func needsRetry(firstPassText: String, image: SubtitleImage) -> Bool {
        guard isEnabled else { return false }
        let trimmed = firstPassText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty && Self.hasVisiblePixels(image)
    }

    /// Prepares `image` with `base`'s settings except `inkAlpha` of 1, then enlarges it.
    ///
    /// A blank preparation stays blank. Otherwise each prepared pixel becomes a 2×2 block
    /// and a 10-pixel border of the prepared background is added on every side.
    /// Line boxes are scaled by 2 and then shifted by that border.
    public func retryImage(
        from image: SubtitleImage,
        preprocessor base: ImagePreprocessor = ImagePreprocessor()
    ) -> PreparedSubtitleImage {
        let preprocessor = ImagePreprocessor(
            padding: base.padding,
            minimumInkHeight: base.minimumInkHeight,
            maximumScale: base.maximumScale,
            maximumPixelWidth: base.maximumPixelWidth,
            inkAlpha: 1,
            lightInkLuminance: base.lightInkLuminance,
            lineGap: base.lineGap
        )
        let prepared = preprocessor.prepare(image)
        if prepared.isBlank {
            return .blank
        }

        let factor = Self.scale
        let pad = Self.padding
        let scaledWidth = prepared.width * factor
        let scaledHeight = prepared.height * factor
        let scaled = nearestNeighbor(prepared.rgba, width: prepared.width, height: prepared.height, factor: factor)
        let width = scaledWidth + pad * 2
        let height = scaledHeight + pad * 2
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        fill(&rgba, width: width, height: height, with: prepared.background)
        blit(scaled, sourceWidth: scaledWidth, into: &rgba, destinationWidth: width, originX: pad, originY: pad)
        let lines = prepared.lines.map { line in
            PreparedTextLine(
                top: line.top * factor + pad,
                bottom: line.bottom * factor + pad,
                left: line.left * factor + pad,
                right: line.right * factor + pad,
                isItalic: line.isItalic
            )
        }
        return PreparedSubtitleImage(
            width: width,
            height: height,
            rgba: rgba,
            scale: prepared.scale * factor,
            lines: lines,
            background: prepared.background,
            isBlank: false
        )
    }

    /// Each source pixel is copied into a `factor` by `factor` block. No filtering.
    private func nearestNeighbor(_ source: [UInt8], width: Int, height: Int, factor: Int) -> [UInt8] {
        let outWidth = width * factor
        let outHeight = height * factor
        var output = [UInt8](repeating: 0, count: outWidth * outHeight * 4)
        guard width > 0, height > 0, factor > 0 else { return output }
        for y in 0..<outHeight {
            let sourceY = y / factor
            for x in 0..<outWidth {
                let sourceX = x / factor
                let from = (sourceY * width + sourceX) * 4
                let to = (y * outWidth + x) * 4
                output[to] = source[from]
                output[to + 1] = source[from + 1]
                output[to + 2] = source[from + 2]
                output[to + 3] = source[from + 3]
            }
        }
        return output
    }

    private func fill(_ buffer: inout [UInt8], width: Int, height: Int, with color: RGBA) {
        for pixel in 0..<(width * height) {
            let index = pixel * 4
            buffer[index] = color.r
            buffer[index + 1] = color.g
            buffer[index + 2] = color.b
            buffer[index + 3] = color.a
        }
    }

    private func blit(
        _ source: [UInt8],
        sourceWidth: Int,
        into destination: inout [UInt8],
        destinationWidth: Int,
        originX: Int,
        originY: Int
    ) {
        guard sourceWidth > 0 else { return }
        let sourceHeight = source.count / (sourceWidth * 4)
        for y in 0..<sourceHeight {
            for x in 0..<sourceWidth {
                let from = (y * sourceWidth + x) * 4
                let to = ((originY + y) * destinationWidth + (originX + x)) * 4
                destination[to] = source[from]
                destination[to + 1] = source[from + 1]
                destination[to + 2] = source[from + 2]
                destination[to + 3] = source[from + 3]
            }
        }
    }
}

/// What the single retry pass did. `.notAttempted` means the first result was kept as-is.
public enum OCRRetryOutcome: String, Equatable, Sendable {
    case notAttempted
    case foundText
    case stillEmpty
}
