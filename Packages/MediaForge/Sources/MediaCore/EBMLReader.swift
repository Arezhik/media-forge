import Foundation

/// Errors from generic EBML / Matroska structure parsing.
///
/// Callers that already have a domain error (PGS2SRT's `MKVReadError`) map these
/// at the boundary. CueFlux maps them onto unreadable and corrupt cues statuses.
public enum EBMLReadError: Error, Equatable, Sendable {
    case truncated
    case notEBML
    case unsupported(String)
}

/// One EBML variable-length integer, including the width marker bit when it was kept.
public struct EBMLVInt: Equatable, Sendable {
    public var value: UInt64
    public var width: Int
    public var marker: UInt64

    public init(value: UInt64, width: Int, marker: UInt64) {
        self.value = value
        self.width = width
        self.marker = marker
    }

    /// Width encoded by the leading zero bits of the first byte. `nil` when the byte is `0` or the width would exceed 8.
    public static func width(of first: UInt8) -> Int? {
        if first == 0 { return nil }
        var width = 1
        var probe = first
        while probe & 0x80 == 0 {
            probe <<= 1
            width += 1
            if width > 8 { return nil }
        }
        return width
    }

    /// Decodes a vint that is already fully buffered.
    /// `stripMarker` clears the length bit. Element IDs keep it; sizes strip it afterwards.
    public static func decode(bytes: [UInt8], stripMarker: Bool) -> EBMLVInt? {
        guard let first = bytes.first, let width = width(of: first), bytes.count == width else {
            return nil
        }
        var value = UInt64(first)
        if width > 1 {
            for byte in bytes.dropFirst() {
                value = (value << 8) | UInt64(byte)
            }
        }
        let marker = UInt64(1) << (8 * width - width)
        if stripMarker {
            value &= ~marker
        }
        return EBMLVInt(value: value, width: width, marker: marker)
    }

    /// Size payload and the "unknown size" flag (every size bit set). `raw` still includes the marker bit.
    public static func sizeFields(raw: UInt64, width: Int) -> (value: UInt64, unknown: Bool) {
        let value = raw & ((UInt64(1) << (7 * width)) - 1)
        let unknown = value == ((UInt64(1) << (7 * width)) - 1)
        return (value, unknown)
    }

    /// Signed EBML integer used by lacing. `raw` still includes the marker bit.
    public static func signed(raw: UInt64, width: Int) -> Int64 {
        let value = raw & ((UInt64(1) << (7 * width)) - 1)
        let bias = (Int64(1) << (7 * width - 1)) - 1
        return Int64(value) - bias
    }
}

/// Element IDs shared by Matroska readers. Values include the vint length bits.
public enum EBMLID {
    public static let ebml: UInt64 = 0x1A45DFA3
    public static let docType: UInt64 = 0x4282
    public static let segment: UInt64 = 0x18538067
    public static let seekHead: UInt64 = 0x114D9B74
    public static let seek: UInt64 = 0x4DBB
    public static let seekID: UInt64 = 0x53AB
    public static let seekPosition: UInt64 = 0x53AC
    public static let info: UInt64 = 0x1549A966
    public static let timestampScale: UInt64 = 0x2AD7B1
    public static let tracks: UInt64 = 0x1654AE6B
    public static let trackEntry: UInt64 = 0xAE
    public static let trackNumber: UInt64 = 0xD7
    public static let trackType: UInt64 = 0x83
    public static let cluster: UInt64 = 0x1F43B675
    public static let cues: UInt64 = 0x1C53BB6B
    public static let cuePoint: UInt64 = 0xBB
    public static let cueTime: UInt64 = 0xB3
    public static let cueTrackPositions: UInt64 = 0xB7
    public static let cueTrack: UInt64 = 0xF7
    public static let cueClusterPosition: UInt64 = 0xF1
    public static let crc: UInt64 = 0xBF
    public static let void: UInt64 = 0xEC
    public static let attachments: UInt64 = 0x1941A469
    public static let chapters: UInt64 = 0x1043A770
    public static let tags: UInt64 = 0x1254C367

    public static let segmentLevel: Set<UInt64> = [
        seekHead, info, tracks, cluster, cues, attachments, chapters, tags
    ]

    /// The four octets of a Cluster element ID. A cue position is checked against these bytes.
    public static let clusterIDBytes: [UInt8] = [0x1F, 0x43, 0xB6, 0x75]
}

/// One element header. Offsets are indexes into the `Data` buffer that was parsed.
public struct EBMLElement: Equatable, Sendable {
    public var id: UInt64
    /// `nil` when the size vint is the unknown-size sentinel.
    public var size: Int64?
    public var headerOffset: Int
    public var dataOffset: Int
    public var headerLength: Int

    public init(id: UInt64, size: Int64?, headerOffset: Int, dataOffset: Int, headerLength: Int) {
        self.id = id
        self.size = size
        self.headerOffset = headerOffset
        self.dataOffset = dataOffset
        self.headerLength = headerLength
    }

    public var payloadEnd: Int? {
        guard let size else { return nil }
        return dataOffset + Int(size)
    }
}

/// One SeekHead entry. `position` is relative to the Segment data start (Matroska rule).
public struct EBMLSeek: Equatable, Sendable {
    public var id: UInt64
    public var position: UInt64

    public init(id: UInt64, position: UInt64) {
        self.id = id
        self.position = position
    }
}

/// EBML header plus the Segment element that follows it, when both fit in the buffer.
public struct EBMLDocumentPrefix: Equatable, Sendable {
    public var docType: String
    public var ebml: EBMLElement
    public var segment: EBMLElement

    public init(docType: String, ebml: EBMLElement, segment: EBMLElement) {
        self.docType = docType
        self.ebml = ebml
        self.segment = segment
    }
}

/// Generic EBML parsing: vint widths, element headers, master walking, and SeekHead entries.
///
/// No AppKit or SwiftUI. File IO stays with the caller; this type only reads `Data`.
public enum EBMLReader {
    public static func readElement(in data: Data, at offset: Int) throws -> EBMLElement {
        if offset < 0 || offset >= data.count {
            throw EBMLReadError.truncated
        }
        let id = try readVInt(in: data, at: offset, stripMarker: false)
        let sizeStart = offset + id.width
        let sizeVInt = try readVInt(in: data, at: sizeStart, stripMarker: false)
        let headerLength = id.width + sizeVInt.width
        let dataOffset = offset + headerLength
        let fields = EBMLVInt.sizeFields(raw: sizeVInt.value, width: sizeVInt.width)
        if fields.unknown {
            return EBMLElement(
                id: id.value,
                size: nil,
                headerOffset: offset,
                dataOffset: dataOffset,
                headerLength: headerLength
            )
        }
        if fields.value > UInt64(Int64.max) {
            throw EBMLReadError.truncated
        }
        return EBMLElement(
            id: id.value,
            size: Int64(fields.value),
            headerOffset: offset,
            dataOffset: dataOffset,
            headerLength: headerLength
        )
    }

    /// Walks the payload of a known-size master element.
    /// Unknown-size children are rejected. Streaming unknown-size clusters stay in the caller.
    public static func children(in data: Data, of element: EBMLElement) throws -> [EBMLElement] {
        guard let end = element.payloadEnd else {
            throw EBMLReadError.unsupported("This EBML element has an unknown size.")
        }
        if element.dataOffset < 0 || end > data.count {
            throw EBMLReadError.truncated
        }
        var offset = element.dataOffset
        var found: [EBMLElement] = []
        while offset + 1 < end {
            if end - offset < 2 { break }
            let mark = offset
            let child = try readElement(in: data, at: offset)
            if let childEnd = child.payloadEnd {
                if childEnd > end { throw EBMLReadError.truncated }
                found.append(child)
                offset = childEnd
            } else {
                throw EBMLReadError.unsupported("This EBML element has an unknown size.")
            }
            if offset <= mark { throw EBMLReadError.truncated }
        }
        return found
    }

    public static func payload(in data: Data, of element: EBMLElement) throws -> Data {
        guard let end = element.payloadEnd else {
            throw EBMLReadError.unsupported("This EBML element has an unknown size.")
        }
        if element.dataOffset < 0 || end > data.count || end < element.dataOffset {
            throw EBMLReadError.truncated
        }
        return data.subdata(in: element.dataOffset..<end)
    }

    public static func unsignedInteger(_ data: Data) -> UInt64 {
        var value: UInt64 = 0
        for byte in data.prefix(8) {
            value = (value << 8) | UInt64(byte)
        }
        return value
    }

    public static func string(_ data: Data) -> String {
        let text = String(data: data, encoding: .utf8) ?? ""
        return text.replacingOccurrences(of: "\0", with: "")
    }

    /// Reads the EBML header and the following Segment. Throws `notEBML` when the DocType is not matroska or webm.
    public static func documentPrefix(in data: Data) throws -> EBMLDocumentPrefix {
        let ebml = try readElement(in: data, at: 0)
        guard ebml.id == EBMLID.ebml else { throw EBMLReadError.notEBML }
        var docType = ""
        for child in try children(in: data, of: ebml) {
            if child.id == EBMLID.docType {
                docType = string(try payload(in: data, of: child))
            }
        }
        let type = docType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard type == "matroska" || type == "webm" else { throw EBMLReadError.notEBML }
        guard let ebmlEnd = ebml.payloadEnd else {
            throw EBMLReadError.unsupported("The EBML header has an unknown size.")
        }
        var offset = ebmlEnd
        while offset + 1 < data.count {
            let mark = offset
            let next = try readElement(in: data, at: offset)
            if next.id == EBMLID.segment {
                return EBMLDocumentPrefix(docType: type, ebml: ebml, segment: next)
            }
            if next.id == EBMLID.void || next.id == EBMLID.crc {
                guard let end = next.payloadEnd else { throw EBMLReadError.truncated }
                offset = end
            } else {
                throw EBMLReadError.notEBML
            }
            if offset <= mark { throw EBMLReadError.truncated }
        }
        throw EBMLReadError.notEBML
    }

    /// Seek entries inside a SeekHead master. Offsets in `data` match `seekHead`.
    public static func seekEntries(in data: Data, seekHead: EBMLElement) throws -> [EBMLSeek] {
        guard seekHead.id == EBMLID.seekHead else {
            throw EBMLReadError.unsupported("Expected a SeekHead element.")
        }
        var entries: [EBMLSeek] = []
        for child in try children(in: data, of: seekHead) {
            if child.id == EBMLID.crc || child.id == EBMLID.void { continue }
            guard child.id == EBMLID.seek else { continue }
            var id: UInt64?
            var position: UInt64?
            for field in try children(in: data, of: child) {
                let bytes = try payload(in: data, of: field)
                if field.id == EBMLID.seekID {
                    id = unsignedInteger(bytes)
                } else if field.id == EBMLID.seekPosition {
                    position = unsignedInteger(bytes)
                }
            }
            if let id, let position {
                entries.append(EBMLSeek(id: id, position: position))
            }
        }
        return entries
    }

    /// Top-level elements whose headers fit in `end` (exclusive). An element whose body runs past `end` is still returned, and walking stops there.
    public static func elements(in data: Data, from start: Int, until end: Int) throws -> [EBMLElement] {
        if start < 0 || end > data.count || start > end { throw EBMLReadError.truncated }
        var offset = start
        var found: [EBMLElement] = []
        while offset + 1 < end {
            if end - offset < 2 { break }
            let mark = offset
            let element: EBMLElement
            do {
                element = try readElement(in: data, at: offset)
            } catch EBMLReadError.truncated {
                break
            }
            if element.dataOffset > end { break }
            found.append(element)
            guard let payloadEnd = element.payloadEnd else { break }
            if payloadEnd > end { break }
            offset = payloadEnd
            if offset <= mark { throw EBMLReadError.truncated }
        }
        return found
    }

    private static func readVInt(in data: Data, at offset: Int, stripMarker: Bool) throws -> EBMLVInt {
        if offset < 0 || offset >= data.count { throw EBMLReadError.truncated }
        let first = data[data.startIndex + offset]
        guard let width = EBMLVInt.width(of: first) else { throw EBMLReadError.truncated }
        if offset + width > data.count { throw EBMLReadError.truncated }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(width)
        for index in 0..<width {
            bytes.append(data[data.startIndex + offset + index])
        }
        guard let decoded = EBMLVInt.decode(bytes: bytes, stripMarker: stripMarker) else {
            throw EBMLReadError.truncated
        }
        return decoded
    }
}
