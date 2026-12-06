import Foundation
import MediaCore

/// One file's cues placement. `cuesOffset` and `firstClusterOffset` are relative to the Segment data start.
public struct CuesInspection: Equatable, Sendable {
    public var status: CuesStatus
    public var cuesOffset: Int64?
    public var firstClusterOffset: Int64?

    public init(status: CuesStatus, cuesOffset: Int64? = nil, firstClusterOffset: Int64? = nil) {
        self.status = status
        self.cuesOffset = cuesOffset
        self.firstClusterOffset = firstClusterOffset
    }
}

/// Reads a bounded prefix of a Matroska file and classifies its Cues.
///
/// The first read is `headerWindow` bytes. When the SeekHead names Cues, the Cues element
/// itself is read up to `cuesReadCap`. Each checked cue position is a 4-byte ID peek.
public struct CuesInspector: Sendable {
    public static let headerWindow = 64 * 1024
    public static let cuesReadCap = 4 * 1024 * 1024
    public static let cuePointPeekLimit = 64

    public var source: CuesByteSource
    public var log: any CuesLogging

    public init(source: CuesByteSource = .file, log: any CuesLogging = DebugCuesLogger()) {
        self.source = source
        self.log = log
    }

    public func inspect(url: URL) -> CuesInspection {
        let inspection = inspectQuiet(url: url)
        log.recordedInspection(name: url.lastPathComponent, status: inspection.status)
        return inspection
    }

    /// Classification without the per-file log line. Tests that build buffers use this.
    public func inspectQuiet(url: URL) -> CuesInspection {
        let size: Int64
        do {
            size = try source.size(url)
        } catch {
            return CuesInspection(status: .unreadable(Self.unreadable(error)))
        }
        if size <= 0 {
            return CuesInspection(status: .unreadable(.truncatedHeader))
        }
        let windowCount = Int(min(Int64(Self.headerWindow), size))
        let window: Data
        do {
            window = try source.read(url, 0, windowCount)
        } catch {
            return CuesInspection(status: .unreadable(Self.unreadable(error)))
        }
        if window.isEmpty {
            return CuesInspection(status: .unreadable(.truncatedHeader))
        }
        let prefix: EBMLDocumentPrefix
        do {
            prefix = try EBMLReader.documentPrefix(in: window)
        } catch let error as EBMLReadError {
            switch error {
            case .notEBML:
                return CuesInspection(status: .unreadable(.notEBML))
            case .truncated:
                return CuesInspection(status: .unreadable(.truncatedHeader))
            case .unsupported:
                return CuesInspection(status: .unreadable(.truncatedHeader))
            }
        } catch {
            return CuesInspection(status: .unreadable(Self.unreadable(error)))
        }
        return classify(url: url, window: window, fileSize: size, prefix: prefix)
    }

    private func classify(url: URL, window: Data, fileSize: Int64, prefix: EBMLDocumentPrefix) -> CuesInspection {
        let segmentStart = prefix.segment.dataOffset
        let segmentEndInWindow: Int
        if let payloadEnd = prefix.segment.payloadEnd {
            segmentEndInWindow = min(window.count, payloadEnd)
        } else {
            segmentEndInWindow = window.count
        }
        let topLevel: [EBMLElement]
        if segmentStart < segmentEndInWindow {
            topLevel = (try? EBMLReader.elements(in: window, from: segmentStart, until: segmentEndInWindow)) ?? []
        } else {
            topLevel = []
        }

        var seekEntries: [EBMLSeek] = []
        if let seekHead = topLevel.first(where: { $0.id == EBMLID.seekHead }),
           let end = seekHead.payloadEnd, end <= window.count {
            seekEntries = (try? EBMLReader.seekEntries(in: window, seekHead: seekHead)) ?? []
        }

        let cuesFromSeek = seekEntries.filter { $0.id == EBMLID.cues }.map(\.position).min()
        let clusterFromSeek = seekEntries.filter { $0.id == EBMLID.cluster }.map(\.position).min()
        let clusterFromWalk = topLevel.first(where: { $0.id == EBMLID.cluster }).map {
            Int64($0.headerOffset - segmentStart)
        }
        let cuesFromWalk = topLevel.first(where: { $0.id == EBMLID.cues }).map {
            Int64($0.headerOffset - segmentStart)
        }

        let clusterOffset = clusterFromSeek.map { Int64($0) } ?? clusterFromWalk
        let cuesOffset = cuesFromSeek.map { Int64($0) } ?? cuesFromWalk

        guard let cuesOffset else {
            return CuesInspection(status: .missing, cuesOffset: nil, firstClusterOffset: clusterOffset)
        }
        guard let clusterOffset else {
            return CuesInspection(status: .corrupt(.dontParse), cuesOffset: cuesOffset, firstClusterOffset: nil)
        }

        let cuesBytes: Data
        do {
            cuesBytes = try readCuesElement(url: url, segmentStart: segmentStart, cuesOffset: cuesOffset, fileSize: fileSize)
        } catch let error as EBMLReadError {
            if case .truncated = error {
                return CuesInspection(status: .corrupt(.dontParse), cuesOffset: cuesOffset, firstClusterOffset: clusterOffset)
            }
            return CuesInspection(status: .corrupt(.dontParse), cuesOffset: cuesOffset, firstClusterOffset: clusterOffset)
        } catch {
            return CuesInspection(status: .unreadable(Self.unreadable(error)))
        }

        let points: [CuePointRecord]
        do {
            points = try parseCuePoints(cuesBytes)
        } catch {
            return CuesInspection(status: .corrupt(.dontParse), cuesOffset: cuesOffset, firstClusterOffset: clusterOffset)
        }

        if points.isEmpty {
            return CuesInspection(status: .corrupt(.dontParse), cuesOffset: cuesOffset, firstClusterOffset: clusterOffset)
        }

        let indexes = peekIndexes(count: points.count)
        for index in indexes {
            for position in points[index].clusterPositions {
                let ok = clusterIDMatches(url: url, segmentStart: segmentStart, position: position, fileSize: fileSize)
                if !ok {
                    return CuesInspection(
                        status: .corrupt(.cueDoesNotPointToCluster),
                        cuesOffset: cuesOffset,
                        firstClusterOffset: clusterOffset
                    )
                }
            }
            if points[index].clusterPositions.isEmpty {
                return CuesInspection(
                    status: .corrupt(.cueDoesNotPointToCluster),
                    cuesOffset: cuesOffset,
                    firstClusterOffset: clusterOffset
                )
            }
        }

        if !timesAreOrdered(points) {
            return CuesInspection(status: .corrupt(.cueTimesNotInOrder), cuesOffset: cuesOffset, firstClusterOffset: clusterOffset)
        }

        if let videoTracks = videoTrackNumbers(in: window, topLevel: topLevel) {
            let cueTracks = Set(points.flatMap(\.trackNumbers))
            if videoTracks.isEmpty || cueTracks.isDisjoint(with: videoTracks) {
                return CuesInspection(
                    status: .corrupt(.noVideoTrackCues),
                    cuesOffset: cuesOffset,
                    firstClusterOffset: clusterOffset
                )
            }
        }

        let placement = CuesPlacement.status(cuesOffset: cuesOffset, firstClusterOffset: clusterOffset)
        return CuesInspection(status: placement, cuesOffset: cuesOffset, firstClusterOffset: clusterOffset)
    }

    private func readCuesElement(url: URL, segmentStart: Int, cuesOffset: Int64, fileSize: Int64) throws -> Data {
        if cuesOffset < 0 { throw EBMLReadError.truncated }
        let absolute = Int64(segmentStart) + cuesOffset
        if absolute < 0 || absolute >= fileSize { throw EBMLReadError.truncated }
        let headerCount = Int(min(16, fileSize - absolute))
        let header = try source.read(url, UInt64(absolute), headerCount)
        let element = try EBMLReader.readElement(in: header, at: 0)
        guard element.id == EBMLID.cues else { throw EBMLReadError.unsupported("Not a Cues element.") }
        guard let size = element.size else { throw EBMLReadError.unsupported("Cues size is unknown.") }
        if size < 0 { throw EBMLReadError.truncated }
        let payloadStart = absolute + Int64(element.headerLength)
        let want = min(Int(size), Self.cuesReadCap)
        if want == 0 { throw EBMLReadError.truncated }
        if payloadStart < 0 || payloadStart >= fileSize { throw EBMLReadError.truncated }
        let payload = try source.read(url, UInt64(payloadStart), want)
        if payload.count < want && Int64(payload.count) < size {
            throw EBMLReadError.truncated
        }
        var wrapped = Data()
        wrapped.append(contentsOf: idBytes(EBMLID.cues))
        wrapped.append(contentsOf: sizeBytes(payload.count))
        wrapped.append(payload)
        return wrapped
    }

    private func parseCuePoints(_ data: Data) throws -> [CuePointRecord] {
        let root = try EBMLReader.readElement(in: data, at: 0)
        guard root.id == EBMLID.cues else { throw EBMLReadError.unsupported("Not a Cues element.") }
        var points: [CuePointRecord] = []
        for child in try EBMLReader.children(in: data, of: root) {
            if child.id == EBMLID.crc || child.id == EBMLID.void { continue }
            guard child.id == EBMLID.cuePoint else { throw EBMLReadError.unsupported("Unexpected Cues child.") }
            var time: UInt64?
            var tracks: [UInt64] = []
            var clusters: [UInt64] = []
            for field in try EBMLReader.children(in: data, of: child) {
                if field.id == EBMLID.cueTime {
                    time = EBMLReader.unsignedInteger(try EBMLReader.payload(in: data, of: field))
                } else if field.id == EBMLID.cueTrackPositions {
                    let parsed = try parseTrackPositions(in: data, element: field)
                    tracks.append(contentsOf: parsed.tracks)
                    if let cluster = parsed.cluster { clusters.append(cluster) }
                }
            }
            guard let time else { throw EBMLReadError.truncated }
            points.append(CuePointRecord(time: time, trackNumbers: tracks, clusterPositions: clusters))
        }
        return points
    }

    private func parseTrackPositions(in data: Data, element: EBMLElement) throws -> (tracks: [UInt64], cluster: UInt64?) {
        var tracks: [UInt64] = []
        var cluster: UInt64?
        for field in try EBMLReader.children(in: data, of: element) {
            let bytes = try EBMLReader.payload(in: data, of: field)
            if field.id == EBMLID.cueTrack {
                tracks.append(EBMLReader.unsignedInteger(bytes))
            } else if field.id == EBMLID.cueClusterPosition {
                cluster = EBMLReader.unsignedInteger(bytes)
            }
        }
        return (tracks, cluster)
    }

    private func timesAreOrdered(_ points: [CuePointRecord]) -> Bool {
        var previous: UInt64 = 0
        for (index, point) in points.enumerated() {
            if index > 0 && point.time < previous { return false }
            previous = point.time
        }
        return true
    }

    private func peekIndexes(count: Int) -> [Int] {
        if count <= 0 { return [] }
        var indexes = Array(0..<min(Self.cuePointPeekLimit, count))
        let last = count - 1
        if !indexes.contains(last) { indexes.append(last) }
        return indexes
    }

    private func clusterIDMatches(url: URL, segmentStart: Int, position: UInt64, fileSize: Int64) -> Bool {
        let absolute = Int64(segmentStart) + Int64(position)
        if absolute < 0 || absolute + 4 > fileSize { return false }
        guard let bytes = try? source.read(url, UInt64(absolute), 4), bytes.count == 4 else {
            return false
        }
        return [UInt8](bytes) == EBMLID.clusterIDBytes
    }

    /// `nil` when Tracks is not fully inside the header window, so the video-cue check is skipped.
    private func videoTrackNumbers(in window: Data, topLevel: [EBMLElement]) -> Set<UInt64>? {
        guard let tracks = topLevel.first(where: { $0.id == EBMLID.tracks }),
              let end = tracks.payloadEnd, end <= window.count else {
            return nil
        }
        guard let entries = try? EBMLReader.children(in: window, of: tracks) else { return nil }
        var video: Set<UInt64> = []
        for entry in entries where entry.id == EBMLID.trackEntry {
            guard let fields = try? EBMLReader.children(in: window, of: entry) else { return nil }
            var number: UInt64?
            var type: UInt64?
            for field in fields {
                guard let payload = try? EBMLReader.payload(in: window, of: field) else { continue }
                if field.id == EBMLID.trackNumber {
                    number = EBMLReader.unsignedInteger(payload)
                } else if field.id == EBMLID.trackType {
                    type = EBMLReader.unsignedInteger(payload)
                }
            }
            if type == 1, let number {
                video.insert(number)
            }
        }
        return video
    }

    private static func unreadable(_ error: Error) -> CuesUnreadableReason {
        if let ebml = error as? EBMLReadError {
            switch ebml {
            case .notEBML: return .notEBML
            case .truncated: return .truncatedHeader
            case .unsupported: return .ioError
            }
        }
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain && ns.code == Int(EACCES) {
            return .permissionDenied
        }
        if ns.domain == NSCocoaErrorDomain && ns.code == CocoaError.fileReadNoPermission.rawValue {
            return .permissionDenied
        }
        return .ioError
    }

    private func idBytes(_ id: UInt64) -> [UInt8] {
        var bytes: [UInt8] = []
        var value = id
        while value > 0 {
            bytes.insert(UInt8(value & 0xFF), at: 0)
            value >>= 8
        }
        return bytes
    }

    private func sizeBytes(_ value: Int) -> [UInt8] {
        var width = 1
        while width < 8 {
            let limit = (1 << (7 * width)) - 2
            if value <= limit { break }
            width += 1
        }
        var stored = UInt64(value) | (UInt64(1) << (7 * width))
        var bytes = [UInt8](repeating: 0, count: width)
        for index in stride(from: width - 1, through: 0, by: -1) {
            bytes[index] = UInt8(stored & 0xFF)
            stored >>= 8
        }
        return bytes
    }
}

private struct CuePointRecord: Equatable {
    var time: UInt64
    var trackNumbers: [UInt64]
    var clusterPositions: [UInt64]
}

/// Byte range reads. The default opens the file. Tests supply a buffer or a throwing source.
public struct CuesByteSource: Sendable {
    public var size: @Sendable (URL) throws -> Int64
    public var read: @Sendable (URL, UInt64, Int) throws -> Data

    public init(
        size: @escaping @Sendable (URL) throws -> Int64,
        read: @escaping @Sendable (URL, UInt64, Int) throws -> Data
    ) {
        self.size = size
        self.read = read
    }

    public static let file = CuesByteSource(
        size: { url in try fileSize(url) },
        read: { url, offset, count in try fileRead(url, offset, count) }
    )

    private static func fileSize(_ url: URL) throws -> Int64 {
        if !FileManager.default.isReadableFile(atPath: url.path) {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.size] as? NSNumber)?.int64Value ?? 0
    }

    private static func fileRead(_ url: URL, _ offset: UInt64, _ count: Int) throws -> Data {
        if count <= 0 { return Data() }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: offset)
        return try handle.read(upToCount: count) ?? Data()
    }
}

public protocol CuesLogging: Sendable {
    func recordedInspection(name: String, status: CuesStatus)
}

/// One DebugLog line per file. The level is the debug log's ordinary info line.
public struct DebugCuesLogger: CuesLogging {
    public init() {}

    public func recordedInspection(name: String, status: CuesStatus) {
        var message = "Cues \(status.word) \(name)"
        if let reason = status.reasonText {
            message += " (\(reason))"
        }
        DebugLog.shared.record(.mkv, message)
    }
}
