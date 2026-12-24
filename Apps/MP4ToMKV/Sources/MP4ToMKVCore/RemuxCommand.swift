import Foundation

public enum RemuxCommandError: Error, Equatable {
    case relativePath(String)
}

public struct RemuxSubtitleInput: Equatable, Sendable {
    public var url: URL
    public var language: String?
    public var title: String?

    public init(url: URL, language: String? = nil, title: String? = nil) {
        self.url = url
        self.language = language
        self.title = title
    }
}

/// `mkvmerge -o <output> <input> [subtitle inputs...]`. All paths are absolute.
/// mkvmerge treats an argument that starts with `@` as an option file, so a relative path is rejected.
public enum RemuxCommand {
    public static func arguments(
        output: URL,
        input: URL,
        subtitleInputs: [RemuxSubtitleInput] = []
    ) throws -> [String] {
        try arguments(output: output.path, input: input.path, subtitleInputs: subtitleInputs)
    }

    public static func arguments(
        output: String,
        input: String,
        subtitleInputs: [RemuxSubtitleInput] = []
    ) throws -> [String] {
        try requireAbsolute([output, input] + subtitleInputs.map(\.url.path))
        var arguments = ["-o", output, input]
        for subtitle in subtitleInputs {
            if let language = subtitle.language, !language.isEmpty {
                arguments += ["--language", "0:\(language)"]
            }
            if let title = subtitle.title, !title.isEmpty {
                arguments += ["--track-name", "0:\(title)"]
            }
            arguments.append(subtitle.url.path)
        }
        return arguments
    }

    private static func requireAbsolute(_ paths: [String]) throws {
        for path in paths {
            guard (path as NSString).isAbsolutePath else {
                throw RemuxCommandError.relativePath(path)
            }
        }
    }
}
