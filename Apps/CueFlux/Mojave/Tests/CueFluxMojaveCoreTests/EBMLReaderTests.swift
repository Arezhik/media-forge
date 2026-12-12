import XCTest
@testable import CueFluxMojaveCore

final class EBMLReaderTests: XCTestCase {
    func testVIntWidthAndSize() {
        XCTAssertEqual(EBMLVInt.width(of: 0x80), 1)
        XCTAssertEqual(EBMLVInt.width(of: 0x1A), 4)
        XCTAssertNil(EBMLVInt.width(of: 0x00))
        let decoded = EBMLVInt.decode(bytes: [0x9F], stripMarker: false)
        XCTAssertEqual(decoded?.width, 1)
        let fields = EBMLVInt.sizeFields(raw: 0x9F, width: 1)
        XCTAssertEqual(fields.value, 0x1F)
        XCTAssertFalse(fields.unknown)
        let unknown = EBMLVInt.sizeFields(raw: 0xFF, width: 1)
        XCTAssertTrue(unknown.unknown)
    }

    func testSignedVIntMatchesLacingBias() {
        // Width 1, stored 0 → bias 63 → -63. Stored value includes the marker bit 0x80.
        XCTAssertEqual(EBMLVInt.signed(raw: 0x80, width: 1), -63)
        XCTAssertEqual(EBMLVInt.signed(raw: 0xBF, width: 1), 0)
    }

    func testElementHeaderAndMasterChildren() throws {
        let payload = Data([0x42, 0x82, 0x84, 0x77, 0x65, 0x62, 0x6D])
        // DocType "webm": id 0x4282, size 4, bytes w e b m.
        var ebml = Data()
        ebml.append(contentsOf: idBytes(EBMLID.ebml))
        ebml.append(contentsOf: sizeBytes(payload.count))
        ebml.append(payload)
        let element = try EBMLReader.readElement(in: ebml, at: 0)
        XCTAssertEqual(element.id, EBMLID.ebml)
        XCTAssertEqual(element.size, Int64(payload.count))
        let children = try EBMLReader.children(in: ebml, of: element)
        XCTAssertEqual(children.map(\.id), [EBMLID.docType])
        XCTAssertEqual(EBMLReader.string(try EBMLReader.payload(in: ebml, of: children[0])), "webm")
    }

    func testSeekHeadEntries() throws {
        let cuesID = idBytes(EBMLID.cues)
        var seek = Data()
        seek.append(element(EBMLID.seekID, Data(cuesID)))
        seek.append(element(EBMLID.seekPosition, uintBytes(3_308)))
        let seekElement = element(EBMLID.seek, seek)
        let head = element(EBMLID.seekHead, seekElement)
        let parsed = try EBMLReader.readElement(in: head, at: 0)
        let entries = try EBMLReader.seekEntries(in: head, seekHead: parsed)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].id, EBMLID.cues)
        XCTAssertEqual(entries[0].position, 3_308)
    }

    func testDocumentPrefixRejectsNonMatroska() throws {
        let header = element(EBMLID.ebml, element(EBMLID.docType, Data("mp4".utf8)))
        XCTAssertThrowsError(try EBMLReader.documentPrefix(in: header)) { error in
            XCTAssertEqual(error as? EBMLReadError, .notEBML)
        }
    }

    func testDocumentPrefixReadsWebMSegment() throws {
        var body = element(EBMLID.ebml, element(EBMLID.docType, Data("webm".utf8)))
        body.append(element(EBMLID.segment, element(EBMLID.cluster, Data([0xE7, 0x81, 0x00]))))
        let prefix = try EBMLReader.documentPrefix(in: body)
        XCTAssertEqual(prefix.docType, "webm")
        XCTAssertEqual(prefix.segment.id, EBMLID.segment)
        let top = try EBMLReader.elements(
            in: body,
            from: prefix.segment.dataOffset,
            until: prefix.segment.payloadEnd ?? body.count
        )
        XCTAssertEqual(top.map(\.id), [EBMLID.cluster])
    }

    private func element(_ id: UInt64, _ payload: Data) -> Data {
        var out = Data()
        out.append(contentsOf: idBytes(id))
        out.append(contentsOf: sizeBytes(payload.count))
        out.append(payload)
        return out
    }

    private func uintBytes(_ value: UInt64) -> Data {
        if value == 0 { return Data([0]) }
        var bytes: [UInt8] = []
        var remaining = value
        while remaining > 0 {
            bytes.insert(UInt8(remaining & 0xFF), at: 0)
            remaining >>= 8
        }
        return Data(bytes)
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

    private func idBytes(_ id: UInt64) -> [UInt8] {
        var bytes: [UInt8] = []
        var value = id
        while value > 0 {
            bytes.insert(UInt8(value & 0xFF), at: 0)
            value >>= 8
        }
        return bytes
    }
}
