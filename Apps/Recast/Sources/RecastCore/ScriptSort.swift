import Foundation

/// Plain `sort` order: lexicographic compare of UTF-8 bytes, not localized string order.
public enum ScriptSort {
    public static func sorted(_ names: [String]) -> [String] {
        names.sorted { left, right in
            // Same order as comparing Array(name.utf8): byte by byte, then the shorter prefix.
            left.utf8.lexicographicallyPrecedes(right.utf8)
        }
    }
}
