import Foundation

/// How Vision should pick a compute device. The default is the current automatic path.
public enum OCRComputeRoute: String, Equatable, Sendable, CaseIterable {
    case automatic
    case metalMain = "metal-main"
    case metalAll = "metal-all"
}

/// How a prepared bitmap is handed to Vision. The default is a `CGImage`.
public enum OCRHandoff: String, Equatable, Sendable, CaseIterable {
    case cgimage
    case ciimage
}

/// The compute route and handoff for one recognition pass.
public struct OCRRequestRoute: Equatable, Sendable {
    public var compute: OCRComputeRoute
    public var handoff: OCRHandoff

    public init(compute: OCRComputeRoute, handoff: OCRHandoff) {
        self.compute = compute
        self.handoff = handoff
    }

    /// Settings off, and the CLI when neither flag is passed.
    public static let automatic = OCRRequestRoute(compute: .automatic, handoff: .cgimage)

    /// Settings "Metal GPU" on. `ciimage` and `metal-all` stay CLI-only.
    public static let settingsMetalGPU = OCRRequestRoute(compute: .metalMain, handoff: .cgimage)
}

/// A Vision compute stage, without importing Vision. `.other` covers stages this build does not name.
public enum OCRComputeStageID: Equatable, Sendable, Hashable {
    case main
    case postProcessing
    case other(String)
}

/// The kind of device a stage can run on. Only `.gpu` is eligible for a Metal pin.
public enum OCRComputeDeviceKind: String, Equatable, Sendable {
    case cpu
    case gpu
    case neuralEngine
    case other
}

/// Which stages to pin, or the automatic request when Metal cannot be used.
public struct OCRComputePlan: Equatable, Sendable {
    /// False means the request keeps today's fields and `setComputeDevice` is not called.
    public var pinsGPU: Bool
    public var pinnedStages: [OCRComputeStageID]
    /// Set when a Metal route has to fall back. The text is `Metal GPU unavailable`.
    public var logMessage: String?

    public init(pinsGPU: Bool, pinnedStages: [OCRComputeStageID], logMessage: String?) {
        self.pinsGPU = pinsGPU
        self.pinnedStages = pinnedStages
        self.logMessage = logMessage
    }

    public var usesAutomaticRequest: Bool { !pinsGPU }

    public static let metalGPUUnavailable = "Metal GPU unavailable"
    public static let metalHandoffUnavailable = "Metal handoff unavailable"

    public static let automatic = OCRComputePlan(pinsGPU: false, pinnedStages: [], logMessage: nil)
}

/// Decides pins from a stage map. VisionOCR applies the plan to a real request.
public enum OCRComputePlanner {
    public static func plan(
        route: OCRComputeRoute,
        stages: [OCRComputeStageID: [OCRComputeDeviceKind]]
    ) -> OCRComputePlan {
        switch route {
        case .automatic:
            return .automatic
        case .metalMain:
            guard stages[.main]?.contains(.gpu) == true else {
                return fallback
            }
            return OCRComputePlan(pinsGPU: true, pinnedStages: [.main], logMessage: nil)
        case .metalAll:
            let pinned = ordered(stages.keys).filter { stages[$0]?.contains(.gpu) == true }
            guard !pinned.isEmpty else { return fallback }
            return OCRComputePlan(pinsGPU: true, pinnedStages: pinned, logMessage: nil)
        }
    }

    private static let fallback = OCRComputePlan(
        pinsGPU: false,
        pinnedStages: [],
        logMessage: OCRComputePlan.metalGPUUnavailable
    )

    /// `.main`, then `.postProcessing`, then any other stage name.
    private static func ordered(_ stages: some Collection<OCRComputeStageID>) -> [OCRComputeStageID] {
        stages.sorted { rank($0) < rank($1) }
    }

    private static func rank(_ stage: OCRComputeStageID) -> String {
        switch stage {
        case .main:
            return "0"
        case .postProcessing:
            return "1"
        case let .other(name):
            return "2\(name)"
        }
    }
}

/// What to do with a requested handoff when a Metal device may be missing.
public enum OCRHandoffResolution: Equatable, Sendable {
    case cgimage
    case ciimage
    /// The caller uses a `CGImage` and logs `Metal handoff unavailable`.
    case cgimageBecauseMetalUnavailable
}

public enum OCRHandoffPlanner {
    public static func resolve(requested: OCRHandoff, metalAvailable: Bool) -> OCRHandoffResolution {
        switch requested {
        case .cgimage:
            return .cgimage
        case .ciimage:
            return metalAvailable ? .ciimage : .cgimageBecauseMetalUnavailable
        }
    }
}
