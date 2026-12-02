import Foundation
import MediaCore
import PGSCore

/// Whether this build can recognize text with Apple Vision.
public enum VisionOCRAvailability {
    public static let isAvailable: Bool = {
        #if canImport(Vision)
        return true
        #else
        return false
        #endif
    }()
}

#if canImport(Vision)
import CoreGraphics
import CoreImage
import CoreML
import Metal
import Vision

/// Reads a decoded PGS bitmap with `VNRecognizeTextRequest`.
///
/// Recognition is accurate, language correction is on, and the language list
/// defaults to English (`en-US`) when the caller does not pass one. The bitmap
/// is prepared by `ImagePreprocessor` first (contrasting background, padding,
/// upscale). Lines come back top to bottom. A line whose ink leans right is
/// marked italic so the pipeline can wrap it in `<i>`.
///
/// Each pass builds its own request and handler. `automatic` does not call
/// `setComputeDevice`. A Metal route pins a GPU when the stage map has one,
/// and otherwise keeps the automatic request.
public struct VisionOCR: SubtitleRecognizing, Sendable {
    public var preprocessor: ImagePreprocessor
    /// When true, an empty first pass on a picture that still has pixels is read once more.
    public var retryIfNoText: Bool
    public var route: OCRComputeRoute
    public var handoff: OCRHandoff
    /// When true, each cue records prepare, handoff, Vision, and extract timings.
    public var benchmark: Bool
    private let timings = OCRBenchmarkCollector()
    private let notices = OnceLogger()

    public init(
        preprocessor: ImagePreprocessor = ImagePreprocessor(),
        retryIfNoText: Bool = true,
        route: OCRComputeRoute = .automatic,
        handoff: OCRHandoff = .cgimage,
        benchmark: Bool = false
    ) {
        self.preprocessor = preprocessor
        self.retryIfNoText = retryIfNoText
        self.route = route
        self.handoff = handoff
        self.benchmark = benchmark
    }

    /// GPU name from the shared Metal device, or "unavailable" when that device is missing.
    public static var chipName: String { SharedMetalContext.shared.chipName }

    public func benchmarkSnapshot() -> [OCRCueTiming] {
        timings.snapshot()
    }

    public func recognize(image: SubtitleImage, languages: [String]) async throws -> OCRResult {
        let prepareStarted = mark()
        let prepared = preprocessor.prepare(image)
        var prepareNanoseconds = elapsed(since: prepareStarted)
        let policy = OCRRetryPolicy(isEnabled: retryIfNoText)

        let first: OCRResult
        var timing = PassTiming.zero
        if prepared.isBlank || prepared.width == 0 || prepared.height == 0 {
            first = OCRResult(text: "", confidence: nil, lines: [])
        } else {
            let pass = try await recognizePrepared(prepared, languages: languages)
            first = pass.result
            timing = pass.timing
        }
        guard policy.needsRetry(firstPassText: first.text, image: image) else {
            return finish(first, prepare: prepareNanoseconds, timing: timing)
        }
        let retryStarted = mark()
        let retryPrepared = policy.retryImage(from: image, preprocessor: preprocessor)
        prepareNanoseconds += elapsed(since: retryStarted)
        if retryPrepared.isBlank || retryPrepared.width == 0 || retryPrepared.height == 0 {
            var kept = first
            kept.retry = .stillEmpty
            return finish(kept, prepare: prepareNanoseconds, timing: timing)
        }
        let second = try await recognizePrepared(retryPrepared, languages: languages)
        if second.result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var kept = first
            kept.retry = .stillEmpty
            return finish(kept, prepare: prepareNanoseconds, timing: timing.adding(second.timing))
        }
        var found = second.result
        found.retry = .foundText
        return finish(found, prepare: prepareNanoseconds, timing: timing.adding(second.timing))
    }

    /// One Vision pass on an already prepared bitmap. The request settings match `makeRequest`.
    private func recognizePrepared(
        _ prepared: PreparedSubtitleImage,
        languages: [String]
    ) async throws -> PassOutcome {
        let tags = languages
        let route = self.route
        let handoff = self.handoff
        let benchmark = self.benchmark
        let notices = self.notices
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let handoffStarted = benchmark ? ContinuousClock().now : nil
                    let built = try Self.makeHandler(
                        prepared: prepared,
                        languages: tags,
                        route: route,
                        handoff: handoff,
                        notices: notices
                    )
                    let handoffNanoseconds = Self.elapsed(since: handoffStarted)
                    let performed = try Self.perform(built, prepared: prepared, benchmark: benchmark)
                    let outcome = PassOutcome(
                        result: performed.result,
                        timing: PassTiming(
                            handoff: handoffNanoseconds,
                            vision: performed.vision,
                            extract: performed.extract
                        )
                    )
                    continuation.resume(returning: outcome)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// The request the recognizer performs. Tests check the level, language
    /// correction, and the English default without needing a picture.
    static func makeRequest(
        languages: [String],
        route: OCRComputeRoute = .automatic,
        notices: OnceLogger? = nil
    ) -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = false
        let tags = languages
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        request.recognitionLanguages = tags.isEmpty ? ["en-US"] : tags
        if route != .automatic {
            applyMetalRoute(request, route: route, notices: notices)
        }
        return request
    }

    /// Pins a GPU when the stage map has one. Otherwise the request stays automatic.
    private static func applyMetalRoute(
        _ request: VNRecognizeTextRequest,
        route: OCRComputeRoute,
        notices: OnceLogger?
    ) {
        let supported = stageDevices(of: request)
        var stageMap: [OCRComputeStageID: [OCRComputeDeviceKind]] = [:]
        var gpus: [OCRComputeStageID: MLComputeDevice] = [:]
        for (stage, devices) in supported {
            let identifier = stageID(stage)
            stageMap[identifier] = devices.map(deviceKind)
            if let gpu = devices.first(where: isGPU) {
                gpus[identifier] = gpu
            }
        }
        let plan = OCRComputePlanner.plan(route: route, stages: stageMap)
        if let message = plan.logMessage {
            notices?.log(message)
        }
        guard plan.pinsGPU else { return }
        request.preferBackgroundProcessing = false
        // `usesCPUOnly` is deprecated, and naming it fails a warnings-as-errors build.
        // The spec still requires the flag off so the GPU pin is allowed.
        request.setValue(false, forKey: "usesCPUOnly")
        for stage in plan.pinnedStages {
            guard let device = gpus[stage], let vnStage = vnStage(stage) else { continue }
            request.setComputeDevice(device, for: vnStage)
        }
    }

    /// KVC keeps this building when the Swift overlay's property starts throwing.
    private static func stageDevices(of request: VNRequest) -> [VNComputeStage: [MLComputeDevice]] {
        guard let raw = request.value(forKey: "supportedComputeStageDevices") else { return [:] }
        if let typed = raw as? [VNComputeStage: [MLComputeDevice]] {
            return typed
        }
        guard let dictionary = raw as? NSDictionary else { return [:] }
        var mapped: [VNComputeStage: [MLComputeDevice]] = [:]
        for (key, value) in dictionary {
            guard let stage = key as? VNComputeStage, let devices = value as? [MLComputeDevice] else { continue }
            mapped[stage] = devices
        }
        return mapped
    }

    private static func makeHandler(
        prepared: PreparedSubtitleImage,
        languages: [String],
        route: OCRComputeRoute,
        handoff: OCRHandoff,
        notices: OnceLogger
    ) throws -> BuiltRequest {
        let request = makeRequest(languages: languages, route: route, notices: notices)
        switch OCRHandoffPlanner.resolve(
            requested: handoff,
            metalAvailable: SharedMetalContext.shared.isAvailable
        ) {
        case .cgimage:
            let cgImage = try PreparedImageRenderer.cgImage(from: prepared)
            return BuiltRequest(request: request, handler: VNImageRequestHandler(cgImage: cgImage, options: [:]))
        case .cgimageBecauseMetalUnavailable:
            notices.log(OCRComputePlan.metalHandoffUnavailable)
            let cgImage = try PreparedImageRenderer.cgImage(from: prepared)
            return BuiltRequest(request: request, handler: VNImageRequestHandler(cgImage: cgImage, options: [:]))
        case .ciimage:
            let image = ciImage(from: prepared)
            guard let handler = SharedMetalContext.shared.imageHandler(for: image) else {
                notices.log(OCRComputePlan.metalHandoffUnavailable)
                let cgImage = try PreparedImageRenderer.cgImage(from: prepared)
                return BuiltRequest(request: request, handler: VNImageRequestHandler(cgImage: cgImage, options: [:]))
            }
            return BuiltRequest(request: request, handler: handler)
        }
    }

    /// The prepared pixels, with no scale, crop, contrast, or color filter.
    private static func ciImage(from prepared: PreparedSubtitleImage) -> CIImage {
        CIImage(
            bitmapData: Data(prepared.rgba),
            bytesPerRow: prepared.width * 4,
            size: CGSize(width: prepared.width, height: prepared.height),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
    }

    private static func perform(
        _ built: BuiltRequest,
        prepared: PreparedSubtitleImage,
        benchmark: Bool
    ) throws -> (result: OCRResult, vision: Int64, extract: Int64) {
        let visionStarted = benchmark ? ContinuousClock().now : nil
        return try autoreleasepool {
            try built.handler.perform([built.request])
            let vision = elapsed(since: visionStarted)
            let extractStarted = benchmark ? ContinuousClock().now : nil
            let mapped = result(from: built.request.results ?? [], prepared: prepared)
            return (mapped, vision, elapsed(since: extractStarted))
        }
    }

    static func result(from observations: [VNRecognizedTextObservation], prepared: PreparedSubtitleImage) -> OCRResult {
        var lines: [RecognizedLine] = []
        var confidences: [Double] = []
        let imageWidth = max(prepared.width, 1)
        let imageHeight = max(prepared.height, 1)
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let pieces = candidate.string
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if pieces.isEmpty { continue }
            let box = observation.boundingBox
            let pixelLeft = Int((box.origin.x * CGFloat(imageWidth)).rounded())
            let pixelHeight = max(1, Int((box.height * CGFloat(imageHeight)).rounded()))
            let pixelTop = Int(((1 - box.origin.y - box.height) * CGFloat(imageHeight)).rounded())
            let sliceHeight = max(1, pixelHeight / pieces.count)
            let confidence = Double(candidate.confidence)
            confidences.append(confidence)
            for (offset, piece) in pieces.enumerated() {
                let top = pixelTop + offset * sliceHeight
                let height = offset == pieces.count - 1 ? max(1, pixelTop + pixelHeight - top) : sliceHeight
                lines.append(RecognizedLine(
                    text: piece,
                    confidence: confidence,
                    isItalic: isItalic(top: top, height: height, lines: prepared.lines),
                    top: top,
                    left: pixelLeft,
                    height: height
                ))
            }
        }
        let text = ReadingOrder.rows(from: lines)
            .map { row in row.map(\.text).joined(separator: " ") }
            .joined(separator: "\n")
        let confidence = confidences.min()
        return OCRResult(text: text, confidence: confidence, lines: lines)
    }

    static func isItalic(top: Int, height: Int, lines: [PreparedTextLine]) -> Bool {
        let bottom = top + max(height, 1)
        var bestOverlap = 0
        var italic = false
        for line in lines {
            let overlap = min(bottom, line.bottom) - max(top, line.top)
            if overlap > bestOverlap {
                bestOverlap = overlap
                italic = line.isItalic
            }
        }
        return bestOverlap > 0 && italic
    }

    private func finish(_ result: OCRResult, prepare: Int64, timing: PassTiming) -> OCRResult {
        if benchmark {
            timings.record(
                prepareNanoseconds: prepare,
                handoffNanoseconds: timing.handoff,
                visionNanoseconds: timing.vision,
                extractNanoseconds: timing.extract
            )
        }
        return result
    }

    private func mark() -> ContinuousClock.Instant? {
        benchmark ? ContinuousClock().now : nil
    }

    private func elapsed(since start: ContinuousClock.Instant?) -> Int64 {
        Self.elapsed(since: start)
    }

    private static func elapsed(since start: ContinuousClock.Instant?) -> Int64 {
        guard let start else { return 0 }
        let parts = start.duration(to: ContinuousClock().now).components
        let nanoseconds = parts.seconds * 1_000_000_000 + parts.attoseconds / 1_000_000_000
        return nanoseconds < 0 ? 0 : nanoseconds
    }

    private static func stageID(_ stage: VNComputeStage) -> OCRComputeStageID {
        if stage == .main { return .main }
        if stage == .postProcessing { return .postProcessing }
        return .other(stage.rawValue)
    }

    private static func vnStage(_ stage: OCRComputeStageID) -> VNComputeStage? {
        switch stage {
        case .main:
            return .main
        case .postProcessing:
            return .postProcessing
        case let .other(name):
            return VNComputeStage(rawValue: name)
        }
    }

    private static func isGPU(_ device: MLComputeDevice) -> Bool {
        if case .gpu = device { return true }
        return false
    }

    private static func deviceKind(_ device: MLComputeDevice) -> OCRComputeDeviceKind {
        switch device {
        case .gpu:
            return .gpu
        case .cpu:
            return .cpu
        case .neuralEngine:
            return .neuralEngine
        @unknown default:
            return .other
        }
    }
}

/// Logs each distinct Metal fallback once per recognizer. The text is the message, never a subtitle.
/// Internal because `VisionOCR.makeRequest` takes it, and tests in another file call that method.
final class OnceLogger: @unchecked Sendable {
    private let lock = NSLock()
    private var seen = Set<String>()

    func log(_ message: String) {
        lock.lock()
        let inserted = seen.insert(message).inserted
        lock.unlock()
        guard inserted else { return }
        DebugLog.shared.record(.ocr, message)
    }
}

/// One Metal `CIContext` for the process. Handlers are still built per cue.
private final class SharedMetalContext: @unchecked Sendable {
    static let shared = SharedMetalContext()

    private let context: CIContext?
    let chipName: String

    var isAvailable: Bool { context != nil }

    private init() {
        guard let device = MTLCreateSystemDefaultDevice() else {
            context = nil
            chipName = "unavailable"
            return
        }
        context = CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
        let name = device.name.trimmingCharacters(in: .whitespacesAndNewlines)
        chipName = name.isEmpty ? "unavailable" : name
    }

    func imageHandler(for image: CIImage) -> VNImageRequestHandler? {
        guard let context else { return nil }
        return VNImageRequestHandler(ciImage: image, options: [.ciContext: context])
    }
}

private struct BuiltRequest {
    var request: VNRecognizeTextRequest
    var handler: VNImageRequestHandler
}

private struct PassTiming: Sendable {
    var handoff: Int64
    var vision: Int64
    var extract: Int64

    static let zero = PassTiming(handoff: 0, vision: 0, extract: 0)

    func adding(_ other: PassTiming) -> PassTiming {
        PassTiming(
            handoff: handoff &+ other.handoff,
            vision: vision &+ other.vision,
            extract: extract &+ other.extract
        )
    }
}

private struct PassOutcome: Sendable {
    var result: OCRResult
    var timing: PassTiming
}

public enum VisionOCRError: Error, Equatable, CustomStringConvertible, LocalizedError {
    case unreadableImage

    public var description: String {
        switch self {
        case .unreadableImage:
            return "The subtitle picture could not be prepared for text recognition."
        }
    }

    public var errorDescription: String? { description }
}

enum PreparedImageRenderer {
    static func cgImage(from prepared: PreparedSubtitleImage) throws -> CGImage {
        let data = Data(prepared.rgba) as CFData
        guard prepared.width > 0, prepared.height > 0, let provider = CGDataProvider(data: data) else {
            throw VisionOCRError.unreadableImage
        }
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        )
        guard let image = CGImage(
            width: prepared.width,
            height: prepared.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: prepared.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        ) else {
            throw VisionOCRError.unreadableImage
        }
        return image
    }
}
#endif
