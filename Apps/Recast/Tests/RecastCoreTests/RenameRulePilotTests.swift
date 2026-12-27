import RecastCore
import Testing

@Suite("RenameRule pilot")
struct RenameRulePilotTests {
    @Test func keepsTheSourceStemAndTargetExtension() {
        #expect(RenameRule.newName(source: "Interview.mp4", target: "Take.mov") == "Interview.mov")
    }

    @Test func aSourceWithoutADotKeepsTheWholeName() {
        #expect(RenameRule.newName(source: "Interview", target: "Take.mov") == "Interview.mov")
    }

    @Test func aTargetWithoutADotDropsTheExtension() {
        #expect(RenameRule.newName(source: "Interview.mp4", target: "Take") == "Interview")
    }
}
