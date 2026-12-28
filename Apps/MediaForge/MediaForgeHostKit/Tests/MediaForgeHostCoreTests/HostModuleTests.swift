import MediaForgeHostCore
import Testing

struct HostModuleTests {
    @Test func moduleOrderTitlesSymbolsAndShortcuts() {
        let modules = HostModule.allCases
        #expect(modules.map(\.rawValue) == ["subtitles", "mkvTools", "rename"])
        #expect(modules.map(\.title) == ["Subtitles", "MKV Tools", "Rename"])
        #expect(modules.map(\.symbolName) == ["captions.bubble", "film.stack", "pencil"])
        #expect(modules.map(\.shortcutKey) == ["1", "2", "3"])
        #expect(modules.map(\.id) == modules)
    }

    @Test func submodeNamesStayDataOnly() {
        #expect(HostModule.subtitles.submodeTitles == ["Text", "PGS"])
        #expect(HostModule.mkvTools.submodeTitles == ["Split/Remux", "Cue Scan", "Validate & Repair"])
        #expect(HostModule.rename.submodeTitles == [])
    }

    @MainActor
    @Test func defaultSelectionIsSubtitles() {
        let host = HostState()
        #expect(host.selectedModule == .subtitles)
    }

    @MainActor
    @Test func storesKeepValuesAcrossModuleSwitches() {
        let host = HostState()
        host.subtitles.note = "srt"
        host.mkvTools.note = "split"
        host.rename.note = "pair"

        host.selectedModule = .mkvTools
        host.selectedModule = .rename
        host.selectedModule = .subtitles

        #expect(host.subtitles.note == "srt")
        #expect(host.mkvTools.note == "split")
        #expect(host.rename.note == "pair")
    }

    @MainActor
    @Test func storesAreStableInstances() {
        let host = HostState()
        let subtitles = host.subtitles
        let mkvTools = host.mkvTools
        let rename = host.rename

        host.selectedModule = .rename
        host.selectedModule = .mkvTools
        host.selectedModule = .subtitles

        #expect(host.subtitles === subtitles)
        #expect(host.mkvTools === mkvTools)
        #expect(host.rename === rename)
    }
}
