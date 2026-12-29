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
        #expect(HostModule.mkvTools.submodeTitles == ["MKVForge", "CueFlux"])
        #expect(HostModule.rename.submodeTitles == [])
        #expect(MKVToolsSubmode.allCases.map(\.title) == HostModule.mkvTools.submodeTitles)
        #expect(MKVToolsSubmode.mkvForge.title == "MKVForge")
        #expect(MKVToolsSubmode.cueFlux.title == "CueFlux")
    }

    @Test func mkvToolsChromeMatchesDesignContract() {
        #expect(MKVToolsChrome.toolHeaderHeight == 52)
        #expect(MKVToolsChrome.windowDefaultWidth == 1140)
        #expect(MKVToolsChrome.windowDefaultHeight == 700)
        #expect(MKVToolsChrome.windowMinWidth == 1100)
        #expect(MKVToolsChrome.windowMinHeight == 640)
        #expect(MKVToolsChrome.selectorSegmentWidth == 128)
        #expect(MKVToolsChrome.toolbarIconPointSize == 16)
        #expect(MKVToolsChrome.headerIconPointSize == 22)
        #expect(MKVToolsChrome.toolbarIconCornerRadius == 3.5)
        #expect(MKVToolsChrome.headerIconCornerRadius == 5)
        #expect(MKVToolsChrome.toolbarIconTitleGap == 6)
        #expect(MKVToolsChrome.headerIconTitleGap == 8)
        #expect(MKVToolsChrome.headerTitlePointSize == 15)
        #expect(MKVToolsChrome.mkvForgeToolbarIcon == "MKVForgeSectionIcon16")
        #expect(MKVToolsChrome.mkvForgeHeaderIcon == "MKVForgeSectionIcon22")
        #expect(MKVToolsChrome.cueFluxToolbarIcon == "CueFluxSectionIcon16")
        #expect(MKVToolsChrome.cueFluxHeaderIcon == "CueFluxSectionIcon22")
    }

    @Test func quitGuardPromptsWhenEitherEmbeddedJobIsRunning() {
        #expect(
            HostQuitGuard.shouldPromptBeforeQuit(
                mkvForgeJobRunning: false,
                cueFluxJobRunning: false
            ) == false
        )
        #expect(
            HostQuitGuard.shouldPromptBeforeQuit(
                mkvForgeJobRunning: true,
                cueFluxJobRunning: false
            )
        )
        #expect(
            HostQuitGuard.shouldPromptBeforeQuit(
                mkvForgeJobRunning: false,
                cueFluxJobRunning: true
            )
        )
        #expect(
            HostQuitGuard.shouldPromptBeforeQuit(
                mkvForgeJobRunning: true,
                cueFluxJobRunning: true
            )
        )
    }

    @Test func embeddedHostReleasesCommand1AndCommand2FromToolMenus() {
        #expect(HostMenuShortcutPolicy.allowsToolShortcut("1", embedded: false))
        #expect(HostMenuShortcutPolicy.allowsToolShortcut("2", embedded: false))
        #expect(HostMenuShortcutPolicy.allowsToolShortcut("3", embedded: false))
        #expect(HostMenuShortcutPolicy.allowsToolShortcut("1", embedded: true) == false)
        #expect(HostMenuShortcutPolicy.allowsToolShortcut("2", embedded: true) == false)
        #expect(HostMenuShortcutPolicy.allowsToolShortcut("3", embedded: true))
        #expect(HostMenuShortcutPolicy.sidebarShortcutKeys == ["1", "2", "3"])
    }

    @MainActor
    @Test func defaultSelectionIsSubtitles() {
        let host = HostState()
        #expect(host.selectedModule == .subtitles)
        #expect(host.mkvTools.selectedSubmode == .mkvForge)
    }

    @MainActor
    @Test func storesKeepValuesAcrossModuleSwitches() {
        let host = HostState()
        host.subtitles.note = "srt"
        host.mkvTools.note = "split"
        host.mkvTools.selectedSubmode = .cueFlux
        host.rename.note = "pair"

        host.selectedModule = .mkvTools
        host.selectedModule = .rename
        host.selectedModule = .subtitles

        #expect(host.subtitles.note == "srt")
        #expect(host.mkvTools.note == "split")
        #expect(host.mkvTools.selectedSubmode == .cueFlux)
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
