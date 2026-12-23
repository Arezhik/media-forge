import Foundation

public enum RemuxCommandError: Error, Equatable {
    case relativePath(String)
}

/// `mkvmerge -o <output> <input>`. Both paths are absolute.
/// mkvmerge treats an argument that starts with `@` as an option file, so a relative path is rejected.
public enum RemuxCommand {
    public static func arguments(output: URL, input: URL) throws -> [String] {
        try arguments(output: output.path, input: input.path)
    }

    public static func arguments(output: String, input: String) throws -> [String] {
        try requireAbsolute(output, input)
        return ["-o", output, input]
    }

    private static func requireAbsolute(_ paths: String...) throws {
        for path in paths where !path.hasPrefix("/") {
            throw RemuxCommandError.relativePath(path)
        }
    }
}
