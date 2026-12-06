import Foundation
import MediaCore

public struct MatroskaTrack: Equatable, Sendable {
    public var number: UInt64
    public var type: UInt64

    public init(number: UInt64, type: UInt64) {
        self.number = number
        self.type = type
    }
}

/// Track list and Segment duration (Duration × TimestampScale, in nanoseconds).
public struct MatroskaSummary: Equatable, Sendable {
    public var tracks: [MatroskaTrack]
    public var sawTracks: Bool
    public var durationNanoseconds: Double?

    public init(tracks: [MatroskaTrack], sawTracks: Bool, durationNanoseconds: Double?) {
        self.tracks = tracks
        self.sawTracks = sawTracks
        self.durationNanoseconds = durationNanoseconds
    }
}

public enum MatroskaSummaryReader {
    public static let durationID: UInt64 = 0x4489
    /// One millisecond. Identical files compare equal.
    public static let toleranceNanoseconds: Double = 1_000_000

    public static func read(url: URL, source: CuesByteSource = .file) throws -> MatroskaSummary {
        let size = try source.size(url)
        let count = Int(min(max(size, 0), 1_048_576))
        let window = try source.read(url, 0, count)
        let prefix = try EBMLReader.documentPrefix(in: window)
        let segmentStart = prefix.segment.dataOffset
        let end = min(window.count, prefix.segment.payloadEnd ?? window.count)
        let top: [EBMLElement]
        if segmentStart < end {
            top = (try? EBMLReader.elements(in: window, from: segmentStart, until: end)) ?? []
        } else {
            top = []
        }

        var seek: [EBMLSeek] = []
        if let seekHead = top.first(where: { $0.id == EBMLID.seekHead }),
           let payloadEnd = seekHead.payloadEnd, payloadEnd <= window.count {
            seek = (try? EBMLReader.seekEntries(in: window, seekHead: seekHead)) ?? []
        }

        let tracks = loadTracks(url: url, source: source, window: window, segmentStart: segmentStart, fileSize: size, top: top, seek: seek)
        let duration = loadDuration(url: url, source: source, window: window, segmentStart: segmentStart, fileSize: size, top: top, seek: seek)
        return MatroskaSummary(tracks: tracks.list, sawTracks: tracks.saw, durationNanoseconds: duration)
    }

    public static func difference(_ original: MatroskaSummary, _ candidate: MatroskaSummary) -> String? {
        if original.sawTracks != candidate.sawTracks || original.tracks != candidate.tracks {
            return "track count differs"
        }
        switch (original.durationNanoseconds, candidate.durationNanoseconds) {
        case (nil, nil):
            return nil
        case let (left?, right?):
            if abs(left - right) <= toleranceNanoseconds { return nil }
            return "duration differs"
        default:
            return "duration differs"
        }
    }

    private static func loadTracks(
        url: URL,
        source: CuesByteSource,
        window: Data,
        segmentStart: Int,
        fileSize: Int64,
        top: [EBMLElement],
        seek: [EBMLSeek]
    ) -> (list: [MatroskaTrack], saw: Bool) {
        if let element = top.first(where: { $0.id == EBMLID.tracks }),
           let parsed = parseTracks(in: window, element: element) {
            return (parsed, true)
        }
        if let position = seek.first(where: { $0.id == EBMLID.tracks })?.position,
           let data = readElement(url: url, source: source, segmentStart: segmentStart, position: position, fileSize: fileSize, id: EBMLID.tracks),
           let element = try? EBMLReader.readElement(in: data, at: 0),
           let parsed = parseTracks(in: data, element: element) {
            return (parsed, true)
        }
        return ([], false)
    }

    private static func loadDuration(
        url: URL,
        source: CuesByteSource,
        window: Data,
        segmentStart: Int,
        fileSize: Int64,
        top: [EBMLElement],
        seek: [EBMLSeek]
    ) -> Double? {
        if let element = top.first(where: { $0.id == EBMLID.info }),
           let duration = parseDuration(in: window, element: element) {
            return duration
        }
        if let position = seek.first(where: { $0.id == EBMLID.info })?.position,
           let data = readElement(url: url, source: source, segmentStart: segmentStart, position: position, fileSize: fileSize, id: EBMLID.info),
           let element = try? EBMLReader.readElement(in: data, at: 0) {
            return parseDuration(in: data, element: element)
        }
        return nil
    }

    private static func parseTracks(in data: Data, element: EBMLElement) -> [MatroskaTrack]? {
        guard let end = element.payloadEnd, end <= data.count else { return nil }
        guard let entries = try? EBMLReader.children(in: data, of: element) else { return nil }
        var tracks: [MatroskaTrack] = []
        for entry in entries where entry.id == EBMLID.trackEntry {
            guard let fields = try? EBMLReader.children(in: data, of: entry) else { return nil }
            var number: UInt64?
            var type: UInt64?
            for field in fields {
                guard let payload = try? EBMLReader.payload(in: data, of: field) else { continue }
                if field.id == EBMLID.trackNumber {
                    number = EBMLReader.unsignedInteger(payload)
                } else if field.id == EBMLID.trackType {
                    type = EBMLReader.unsignedInteger(payload)
                }
            }
            if let number, let type {
                tracks.append(MatroskaTrack(number: number, type: type))
            }
        }
        return tracks.sorted { $0.number < $1.number }
    }

    /// `nil` when the element is not fully in `data`. A present Info with no Duration returns nil duration via the outer optional of the caller... 
    /// This returns the nanosecond duration, or nil when Duration is absent. It returns nil also when the element is truncated, which the caller treats as "no duration".
    private static func parseDuration(in data: Data, element: EBMLElement) -> Double? {
        guard let end = element.payloadEnd, end <= data.count else { return nil }
        guard let fields = try? EBMLReader.children(in: data, of: element) else { return nil }
        var scale: UInt64 = 1_000_000
        var duration: Double?
        for field in fields {
            guard let payload = try? EBMLReader.payload(in: data, of: field) else { continue }
            if field.id == EBMLID.timestampScale {
                let value = EBMLReader.unsignedInteger(payload)
                if value > 0 { scale = value }
            } else if field.id == durationID {
                duration = floatValue(payload)
            }
        }
        guard let duration else { return nil }
        return duration * Double(scale)
    }

    private static func readElement(
        url: URL,
        source: CuesByteSource,
        segmentStart: Int,
        position: UInt64,
        fileSize: Int64,
        id: UInt64
    ) -> Data? {
        let absolute = Int64(segmentStart) + Int64(position)
        if absolute < 0 || absolute >= fileSize { return nil }
        let headerCount = Int(min(16, fileSize - absolute))
        guard let header = try? source.read(url, UInt64(absolute), headerCount),
              let element = try? EBMLReader.readElement(in: header, at: 0),
              element.id == id,
              let size = element.size, size >= 0 else { return nil }
        let total = element.headerLength + Int(size)
        if total <= 0 || absolute + Int64(total) > fileSize { return nil }
        return try? source.read(url, UInt64(absolute), total)
    }

    private static func floatValue(_ data: Data) -> Double? {
        if data.count == 4 {
            var bits: UInt32 = 0
            for byte in data { bits = (bits << 8) | UInt32(byte) }
            return Double(Float(bitPattern: bits))
        }
        if data.count == 8 {
            var bits: UInt64 = 0
            for byte in data { bits = (bits << 8) | UInt64(byte) }
            return Double(bitPattern: bits)
        }
        return nil
    }
}
