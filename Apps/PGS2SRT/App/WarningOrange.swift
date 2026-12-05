import AppKit
import SwiftUI

/// One warning color for skipped rows, the skipped-drop banner, and Review Next Problem.
/// Light `#A84A00`, dark `#FFB340`. This is a foreground color, not a fill.
enum WarningOrange {
    static let color = Color(nsColor: nsColor)

    static let nsColor = NSColor(name: NSColor.Name("warningOrange")) { appearance in
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if dark {
            return NSColor(srgbRed: 1, green: 179.0 / 255.0, blue: 64.0 / 255.0, alpha: 1)
        }
        return NSColor(srgbRed: 168.0 / 255.0, green: 74.0 / 255.0, blue: 0, alpha: 1)
    }
}
