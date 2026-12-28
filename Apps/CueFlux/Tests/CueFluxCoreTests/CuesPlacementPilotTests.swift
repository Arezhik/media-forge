import CueFluxCore
import Testing

@Suite("CuesPlacement pilot")
struct CuesPlacementPilotTests {
    @Test func cuesBeforeTheClusterAreFront() {
        #expect(CuesPlacement.status(cuesOffset: 10, firstClusterOffset: 20) == .front)
    }

    @Test func cuesAfterTheClusterAreEnd() {
        #expect(CuesPlacement.status(cuesOffset: 30, firstClusterOffset: 20) == .end)
    }

    @Test func theSameOffsetIsCorrupt() {
        #expect(CuesPlacement.status(cuesOffset: 20, firstClusterOffset: 20) == .corrupt(.dontParse))
    }
}
