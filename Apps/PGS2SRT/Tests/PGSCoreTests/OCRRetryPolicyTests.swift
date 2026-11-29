import XCTest
@testable import PGSCore

final class OCRRetryPolicyTests: XCTestCase {
    func testNeedsRetryMatrix() {
        let visible = image(width: 2, height: 1, fill: (255, 255, 255, 255))
        let faint = image(width: 1, height: 1, fill: (255, 255, 255, 1))
        let clear = image(width: 3, height: 2, fill: (0, 0, 0, 0))
        let policy = OCRRetryPolicy()

        XCTAssertTrue(policy.isEnabled)
        XCTAssertEqual(OCRRetryPolicy.scale, 2)
        XCTAssertEqual(OCRRetryPolicy.padding, 10)
        XCTAssertTrue(OCRRetryPolicy.hasVisiblePixels(visible))
        XCTAssertTrue(OCRRetryPolicy.hasVisiblePixels(faint))
        XCTAssertFalse(OCRRetryPolicy.hasVisiblePixels(clear))

        XCTAssertTrue(policy.needsRetry(firstPassText: "", image: visible))
        XCTAssertTrue(policy.needsRetry(firstPassText: "", image: faint))
        XCTAssertFalse(policy.needsRetry(firstPassText: "", image: clear))
        XCTAssertFalse(policy.needsRetry(firstPassText: "Hello", image: visible))
        XCTAssertFalse(policy.needsRetry(firstPassText: " x ", image: visible))
        XCTAssertTrue(policy.needsRetry(firstPassText: " \n\t ", image: visible))
        XCTAssertFalse(OCRRetryPolicy(isEnabled: false).needsRetry(firstPassText: "", image: visible))
        XCTAssertEqual(OCRResult(text: "Hi").retry, .notAttempted)
    }

    func testRetryImageScalesPadsAndKeepsAFaintPixel() {
        let source = image(width: 3, height: 2, fill: (255, 255, 255, 255))
        let base = ImagePreprocessor(
            padding: 2,
            minimumInkHeight: 1,
            maximumScale: 1,
            maximumPixelWidth: 64,
            inkAlpha: 16,
            lightInkLuminance: 140,
            lineGap: 3
        )
        let probe = ImagePreprocessor(
            padding: base.padding,
            minimumInkHeight: base.minimumInkHeight,
            maximumScale: base.maximumScale,
            maximumPixelWidth: base.maximumPixelWidth,
            inkAlpha: 1,
            lightInkLuminance: base.lightInkLuminance,
            lineGap: base.lineGap
        )
        let prepared = probe.prepare(source)
        XCTAssertFalse(prepared.isBlank)

        let retry = OCRRetryPolicy().retryImage(from: source, preprocessor: base)
        XCTAssertEqual(retry.width, prepared.width * 2 + 20)
        XCTAssertEqual(retry.height, prepared.height * 2 + 20)
        XCTAssertEqual(retry.scale, prepared.scale * 2)
        XCTAssertEqual(retry.background, prepared.background)
        XCTAssertFalse(retry.isBlank)
        XCTAssertEqual(retry.lines.count, prepared.lines.count)
        for (line, original) in zip(retry.lines, prepared.lines) {
            XCTAssertEqual(line.top, original.top * 2 + 10)
            XCTAssertEqual(line.bottom, original.bottom * 2 + 10)
            XCTAssertEqual(line.left, original.left * 2 + 10)
            XCTAssertEqual(line.right, original.right * 2 + 10)
            XCTAssertEqual(line.isItalic, original.isItalic)
        }

        let border = prepared.background
        var sawInk = false
        for y in 0..<retry.height {
            for x in 0..<retry.width {
                let onBorder = x < 10 || y < 10 || x >= retry.width - 10 || y >= retry.height - 10
                if onBorder {
                    XCTAssertEqual(retry.color(x: x, y: y), border)
                } else if retry.color(x: x, y: y) != border {
                    sawInk = true
                }
            }
        }
        XCTAssertTrue(sawInk)
        XCTAssertEqual(retry.color(x: 10, y: 10), prepared.color(x: 0, y: 0))
        XCTAssertEqual(retry.color(x: 11, y: 11), prepared.color(x: 0, y: 0))

        let clear = image(width: 4, height: 4, fill: (10, 20, 30, 0))
        let blank = OCRRetryPolicy().retryImage(from: clear, preprocessor: base)
        XCTAssertTrue(blank.isBlank)
        XCTAssertEqual(blank, .blank)

        let faint = image(width: 1, height: 1, fill: (255, 255, 255, 1))
        XCTAssertTrue(ImagePreprocessor().prepare(faint).isBlank)
        XCTAssertFalse(OCRRetryPolicy().retryImage(from: faint).isBlank)
    }

    private func image(width: Int, height: Int, fill: (UInt8, UInt8, UInt8, UInt8)) -> SubtitleImage {
        var rgba = [UInt8]()
        rgba.reserveCapacity(width * height * 4)
        for _ in 0..<(width * height) {
            rgba.append(fill.0)
            rgba.append(fill.1)
            rgba.append(fill.2)
            rgba.append(fill.3)
        }
        return SubtitleImage(
            width: width,
            height: height,
            rgba: rgba,
            originX: 0,
            originY: 0,
            videoWidth: 100,
            videoHeight: 100
        )
    }
}
