import PGSCore
import Testing

@Suite("SRTOutputPath pilot")
struct SRTOutputPathPilotTests {
    @Test func numberOneKeepsTheBaseName() {
        #expect(SRTOutputPath.numbered("Movie.srt", number: 1) == "Movie.srt")
    }

    @Test func numberTwoInsertsBeforeTheExtension() {
        #expect(SRTOutputPath.numbered("/tmp/Movie.srt", number: 2) == "/tmp/Movie 2.srt")
    }

    @Test func aBareFileNameGetsNoDirectory() {
        #expect(SRTOutputPath.numbered("Movie.srt", number: 2) == "Movie 2.srt")
    }
}
