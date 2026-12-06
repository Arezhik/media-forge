#if canImport(AppKit)
import AppKit
#endif
#if canImport(SwiftUI)
import SwiftUI
#endif

/// One warning color for flagged rows. PGS2SRT and CueFlux both use this token.
/// Light `#A84A00`, dark `#FFB340`. A foreground color, not a fill.
/// The AppKit color is compiled only where AppKit exists, so Linux `swift test` still builds.
public enum WarningOrange: Sendable {
    public static let name = "warningOrange"

    #if canImport(AppKit) && canImport(SwiftUI)
    public static var color: Color {
        Color(nsColor: nsColor)
    }

    public static let nsColor = NSColor(name: NSColor.Name(name)) { appearance in
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if dark {
            return NSColor(srgbRed: 1, green: 179.0 / 255.0, blue: 64.0 / 255.0, alpha: 1)
        }
        return NSColor(srgbRed: 168.0 / 255.0, green: 74.0 / 255.0, blue: 0, alpha: 1)
    }
    #endif
}
