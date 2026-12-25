import Foundation

public struct C608SubtitleTrack: Equatable, Sendable {
    public var subtitleIndex: Int
    public var language: String?
    public var title: String?

    public init(subtitleIndex: Int, language: String? = nil, title: String? = nil) {
        self.subtitleIndex = subtitleIndex
        self.language = language
        self.title = title
    }
}

public enum C608SubtitleProbe {
    public static func arguments(inputPath: String) -> [String] {
        [
            "-v", "error",
            "-select_streams", "s",
            "-show_entries", "stream=codec_tag_string:stream_tags=language,title",
            "-of", "json",
            inputPath
        ]
    }

    public static func tracks(from data: Data) throws -> [C608SubtitleTrack] {
        guard
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let streams = root["streams"] as? [[String: Any]]
        else {
            throw C608SubtitleProbeError.invalidOutput
        }

        return streams.enumerated().compactMap { index, stream in
            guard (stream["codec_tag_string"] as? String)?.lowercased() == "c608" else {
                return nil
            }
            let tags = stream["tags"] as? [String: String]
            return C608SubtitleTrack(
                subtitleIndex: index,
                language: tags?["language"],
                title: tags?["title"]
            )
        }
    }
}

public enum C608SubtitleProbeError: Error, Equatable {
    case invalidOutput
}

public enum C608SubtitleExtraction {
    public static func arguments(
        inputPath: String,
        track: C608SubtitleTrack,
        outputPath: String
    ) -> [String] {
        var arguments = [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-i", inputPath,
            "-map", "0:s:\(track.subtitleIndex)",
            "-c:s", "srt",
            "-f", "srt"
        ]
        if let language = track.language, !language.isEmpty {
            arguments += ["-metadata:s:s:0", "language=\(language)"]
        }
        if let title = track.title, !title.isEmpty {
            arguments += ["-metadata:s:s:0", "title=\(title)"]
        }
        arguments.append(outputPath)
        return arguments
    }
}
