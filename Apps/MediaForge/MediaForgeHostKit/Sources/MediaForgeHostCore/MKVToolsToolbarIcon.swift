#if canImport(AppKit)
import AppKit

/// NSSegmentedControl ignores SwiftUI frame and clip, so each toolbar icon is
/// drawn at `MKVToolsChrome.toolbarIconPointSize` with rounded corners.
@MainActor
public enum MKVToolsToolbarIcon {
    public static func roundedImage(
        named name: String,
        pointSize: Double,
        cornerRadius: Double
    ) -> NSImage {
        let source = NSImage(named: name) ?? NSImage()
        return roundedImage(source, pointSize: pointSize, cornerRadius: cornerRadius)
    }

    public static func roundedImage(
        _ source: NSImage,
        pointSize: Double,
        cornerRadius: Double
    ) -> NSImage {
        let size = NSSize(width: CGFloat(pointSize), height: CGFloat(pointSize))
        let radius = CGFloat(cornerRadius)
        let isolated = (source.copy() as? NSImage) ?? NSImage()
        isolated.isTemplate = false
        let payload = isolated.tiffRepresentation
        let image = NSImage(size: size, flipped: false) { destination in
            guard let context = NSGraphicsContext.current else {
                return false
            }
            context.imageInterpolation = .high
            NSBezierPath(roundedRect: destination, xRadius: radius, yRadius: radius).addClip()
            if let payload, let drawn = NSImage(data: payload) {
                drawn.draw(in: destination, from: .zero, operation: .sourceOver, fraction: 1)
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
#endif
