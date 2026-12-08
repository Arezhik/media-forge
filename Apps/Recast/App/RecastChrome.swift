import RecastCore
import SwiftUI

enum RecastChrome {
    static func failure(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFF6961) : Color(hex: 0xC4001A)
    }

    static func success(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x32D74B) : Color(hex: 0x1F8A3B)
    }

    static func folder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x7BBDEE) : Color(hex: 0x2478BA)
    }

    static func arrow(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x858687) : Color(hex: 0x808080)
    }

    static func bannerFill(green: Bool, scheme: ColorScheme) -> Color {
        if green {
            return scheme == .dark ? Color(hex: 0x192F1F) : Color(hex: 0xEAF6EC)
        }
        return scheme == .dark ? Color(hex: 0x382223) : Color(hex: 0xFDECEE)
    }
}

extension Color {
    init(hex: UInt32) {
        let red = Double((hex >> 16) & 0xFF) / 255
        let green = Double((hex >> 8) & 0xFF) / 255
        let blue = Double(hex & 0xFF) / 255
        self.init(red: red, green: green, blue: blue)
    }
}

func clashReason(_ clash: ClashReason) -> String {
    switch clash {
    case .duplicateNewName:
        return "Same new name as another row"
    case .overwritesExistingFile:
        return "Would overwrite an existing file"
    }
}
