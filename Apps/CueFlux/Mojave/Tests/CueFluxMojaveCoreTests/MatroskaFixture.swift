import Foundation
@testable import CueFluxMojaveCore

/// Small Matroska files for cues-placement tests. Positions in the SeekHead match the bytes that follow it.
enum MatroskaFixture {
    struct CueSpec {
        var time: UInt64
        var track: UInt64
        /// `nil` points at the real Cluster. Any other value is written as CueClusterPosition.
        var clusterPosition: UInt64?
    }

    static func file(
        docType: String = "matroska",
        cuesAtFront: Bool = false,
        includeCues: Bool = true,
        includeCluster: Bool = true,
        tracks: [(number: UInt64, type: UInt64)]? = [(number: 1, type: 1)],
        cues: [CueSpec] = [CueSpec(time: 0, track: 1, clusterPosition: nil)],
        cuesPayloadOverride: Data? = nil,
        pushTracksPastHeader: Bool = false
    ) -> Data {
        let tracksElement = tracks.map(Self.tracks) ?? Data()
        let clusterElement = includeCluster ? cluster() : Data()
        let gap = pushTracksPastHeader ? void(70_000) : Data()

        var seek = Data()
        var cuesElement = Data()
        for _ in 0..<8 {
            let tracksPos = seek.count + gap.count
            let afterTracks = tracksPos + tracksElement.count
            let cuesPos: Int
            let clusterPos: Int
            if cuesAtFront {
                cuesPos = afterTracks
                clusterPos = afterTracks + cuesElement.count
            } else {
                clusterPos = afterTracks
                cuesPos = afterTracks + clusterElement.count
            }
            let resolved = cues.map { spec in
                CueSpec(time: spec.time, track: spec.track, clusterPosition: spec.clusterPosition ?? UInt64(clusterPos))
            }
            let nextCues: Data
            if includeCues {
                if let cuesPayloadOverride {
                    nextCues = element(0x1C53BB6B, cuesPayloadOverride)
                } else {
                    nextCues = cuesElementBytes(resolved)
                }
            } else {
                nextCues = Data()
            }
            var entries: [(UInt64, Int)] = []
            if tracks != nil { entries.append((0x1654AE6B, tracksPos)) }
            if includeCluster { entries.append((0x1F43B675, clusterPos)) }
            if includeCues { entries.append((0x1C53BB6B, cuesPos)) }
            let nextSeek = seekHead(entries)
            if nextSeek.count == seek.count && nextCues.count == cuesElement.count {
                seek = nextSeek
                cuesElement = nextCues
                break
            }
            seek = nextSeek
            cuesElement = nextCues
        }

        var payload = Data()
        payload.append(seek)
        payload.append(gap)
        payload.append(tracksElement)
        if cuesAtFront {
            payload.append(cuesElement)
            payload.append(clusterElement)
        } else {
            payload.append(clusterElement)
            payload.append(cuesElement)
        }
        return header(docType) + element(0x18538067, payload)
    }

    static func memorySource(_ data: Data, url: URL = URL(fileURLWithPath: "/tmp/cueflux-fixture.mkv")) -> (URL, CuesByteSource) {
        let bytes = data
        let path = url.path
        let source = CuesByteSource(
            size: { candidate in
                guard candidate.path == path else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT)) }
                return Int64(bytes.count)
            },
            read: { candidate, offset, count in
                guard candidate.path == path else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT)) }
                if count <= 0 { return Data() }
                let start = Int(offset)
                if start < 0 || start > bytes.count {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))
                }
                let end = min(bytes.count, start + count)
                return bytes.subdata(in: start..<end)
            }
        )
        return (url, source)
    }

    private static func header(_ docType: String) -> Data {
        var payload = Data()
        payload.append(uint(0x4286, 1))
        payload.append(uint(0x42F7, 1))
        payload.append(uint(0x42F2, 4))
        payload.append(uint(0x42F3, 8))
        payload.append(string(0x4282, docType))
        payload.append(uint(0x4287, 4))
        payload.append(uint(0x4285, 2))
        return element(0x1A45DFA3, payload)
    }

    private static func tracks(_ entries: [(number: UInt64, type: UInt64)]) -> Data {
        var body = Data()
        for entry in entries {
            var fields = Data()
            fields.append(uint(0xD7, entry.number))
            fields.append(uint(0x83, entry.type))
            body.append(element(0xAE, fields))
        }
        return element(0x1654AE6B, body)
    }

    private static func cluster() -> Data {
        element(0x1F43B675, uint(0xE7, 0))
    }

    private static func cuesElementBytes(_ cues: [CueSpec]) -> Data {
        var body = Data()
        for cue in cues {
            var point = Data()
            point.append(uint(0xB3, cue.time))
            var positions = Data()
            positions.append(uint(0xF7, cue.track))
            positions.append(uint(0xF1, cue.clusterPosition ?? 0))
            point.append(element(0xB7, positions))
            body.append(element(0xBB, point))
        }
        return element(0x1C53BB6B, body)
    }

    private static func seekHead(_ entries: [(UInt64, Int)]) -> Data {
        var body = Data()
        for entry in entries {
            var seek = Data()
            seek.append(element(0x53AB, Data(idBytes(entry.0))))
            seek.append(uint(0x53AC, UInt64(entry.1)))
            body.append(element(0x4DBB, seek))
        }
        return element(0x114D9B74, body)
    }

    private static func void(_ count: Int) -> Data {
        element(0xEC, Data(repeating: 0, count: count))
    }

    private static func element(_ id: UInt64, _ payload: Data) -> Data {
        var out = Data()
        out.append(contentsOf: idBytes(id))
        out.append(contentsOf: sizeBytes(payload.count))
        out.append(payload)
        return out
    }

    private static func uint(_ id: UInt64, _ value: UInt64) -> Data {
        element(id, uintPayload(value))
    }

    private static func uintPayload(_ value: UInt64) -> Data {
        if value == 0 { return Data([0]) }
        var bytes: [UInt8] = []
        var remaining = value
        while remaining > 0 {
            bytes.insert(UInt8(remaining & 0xFF), at: 0)
            remaining >>= 8
        }
        return Data(bytes)
    }

    private static func string(_ id: UInt64, _ value: String) -> Data {
        element(id, Data(value.utf8))
    }

    private static func sizeBytes(_ value: Int) -> [UInt8] {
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

    private static func idBytes(_ id: UInt64) -> [UInt8] {
        var bytes: [UInt8] = []
        var value = id
        while value > 0 {
            bytes.insert(UInt8(value & 0xFF), at: 0)
            value >>= 8
        }
        return bytes
    }
}
