import Foundation

/// New file name: stem of the source name, extension of the target name.
public enum RenameRule {
    public static func newName(source: String, target: String) -> String {
        let stem: String
        if let dot = source.lastIndex(of: ".") {
            stem = String(source[..<dot])
        } else {
            stem = source
        }
        let ext: String
        if let dot = target.lastIndex(of: ".") {
            ext = String(target[dot...])
        } else {
            ext = ""
        }
        return stem + ext
    }
}
