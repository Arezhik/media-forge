import Foundation

/// Pure decision for the UI-test window presenter.
///
/// A Settings window (or any other non-main window) is never success. The main
/// window has to be visible and key. The presenter supplies `isMain` by comparing
/// the window identifier to the app's main-window id.
public enum UITestingWindowPolicy: Sendable {
    /// Pause between presenter steps.
    public static let stepSeconds: TimeInterval = 0.15

    /// Stop asking after this much time. Matches the UI-test window wait.
    public static let deadlineSeconds: TimeInterval = 10

    /// How many steps fit in `deadlineSeconds`.
    public static var maxAttempts: Int {
        Int((deadlineSeconds / stepSeconds).rounded(.up))
    }

    public struct WindowSnapshot: Equatable, Sendable {
        public var isMain: Bool
        public var isVisible: Bool
        public var isKey: Bool

        public init(isMain: Bool, isVisible: Bool, isKey: Bool) {
            self.isMain = isMain
            self.isVisible = isVisible
            self.isKey = isKey
        }
    }

    public enum Decision: Equatable, Sendable {
        /// Main window is visible and key.
        case done
        /// Main window exists. Bring that window forward. Do not open another.
        case orderFront
        /// No main window yet. Ask SwiftUI to open one.
        case open
        /// The deadline passed and the main window is still not visible and key.
        case giveUp
    }

    /// - Parameters:
    ///   - windows: Snapshots of the windows AppKit currently has.
    ///   - attempt: Zero-based step index.
    ///   - elapsed: Seconds since the presenter started.
    public static func decide(
        windows: [WindowSnapshot],
        attempt: Int,
        elapsed: TimeInterval
    ) -> Decision {
        if elapsed >= deadlineSeconds || attempt >= maxAttempts {
            return .giveUp
        }
        guard let main = windows.first(where: \.isMain) else {
            return .open
        }
        if main.isVisible && main.isKey {
            return .done
        }
        return .orderFront
    }
}
