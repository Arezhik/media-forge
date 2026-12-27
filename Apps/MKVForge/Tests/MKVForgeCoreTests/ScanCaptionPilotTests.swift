import MKVForgeCore
import Testing

@Suite("ScanCaption pilot")
struct ScanCaptionPilotTests {
    @Test func oneItemStaysSingular() {
        #expect(ScanCaption.count(1, "MKV file") == "1 MKV file")
    }

    @Test func manyItemsPluralize() {
        #expect(ScanCaption.count(7, "MKV file") == "7 MKV files")
    }

    @Test func splitScanNamesTheFoldersItNeeds() {
        #expect(ScanCaption.needsFolders(.split) == "Choose a Source and an Output folder to scan")
        #expect(ScanCaption.scanning(.listing) == "Scanning…")
    }
}
