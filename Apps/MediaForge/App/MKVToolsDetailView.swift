import CueFluxUI
import MediaForgeHostCore
import MKVForgeUI
import SwiftUI

/// MKV Tools detail: a 52 pt tool header, then the embedded tool body.
struct MKVToolsDetailView: View {
    @Bindable var host: HostState
    var embed: MKVToolsEmbedStore

    var body: some View {
        VStack(spacing: 0) {
            header
            toolBody
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var header: some View {
        ZStack {
            HStack(spacing: 12) {
                leading
                Spacer(minLength: 8)
                trailing
            }
            center
        }
        .padding(.horizontal, 16)
        .frame(height: MKVToolsChrome.toolHeaderHeight)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private var leading: some View {
        HStack(alignment: .center, spacing: MKVToolsChrome.headerIconTitleGap) {
            SectionIcon(
                name: headerIconName,
                pointSize: MKVToolsChrome.headerIconPointSize,
                cornerRadius: MKVToolsChrome.headerIconCornerRadius
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(host.mkvTools.selectedSubmode.title)
                    .font(.system(size: MKVToolsChrome.headerTitlePointSize, weight: .semibold))
                if host.mkvTools.selectedSubmode == .mkvForge {
                    Text(embed.mkvForge.embeddedHeaderSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private var center: some View {
        if host.mkvTools.selectedSubmode == .mkvForge {
            MKVForgeModePicker(model: embed.mkvForge)
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch host.mkvTools.selectedSubmode {
        case .mkvForge:
            MKVForgePrimaryAction(model: embed.mkvForge)
        case .cueFlux:
            CueFluxToolbarActions(model: embed.cueFlux)
        }
    }

    @ViewBuilder
    private var toolBody: some View {
        switch host.mkvTools.selectedSubmode {
        case .mkvForge:
            MKVForgeUI.ContentView(isEmbedded: true)
                .environmentObject(embed.mkvForge)
        case .cueFlux:
            CueFluxUI.ContentView(isEmbedded: true)
                .environmentObject(embed.cueFlux)
        }
    }

    private var headerIconName: String {
        switch host.mkvTools.selectedSubmode {
        case .mkvForge: MKVToolsChrome.mkvForgeHeaderIcon
        case .cueFlux: MKVToolsChrome.cueFluxHeaderIcon
        }
    }
}

/// Window-toolbar selector. Each segment is the section icon plus the app name.
struct MKVToolsSelector: View {
    @Binding var selection: MKVToolsSubmode

    var body: some View {
        Picker("MKV Tools", selection: $selection) {
            ForEach(MKVToolsSubmode.allCases) { mode in
                segment(mode).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel("MKV Tools")
        .frame(width: MKVToolsChrome.selectorSegmentWidth * 2)
    }

    private func segment(_ mode: MKVToolsSubmode) -> some View {
        HStack(spacing: MKVToolsChrome.toolbarIconTitleGap) {
            SectionIcon(
                name: toolbarIconName(mode),
                pointSize: MKVToolsChrome.toolbarIconPointSize,
                cornerRadius: MKVToolsChrome.toolbarIconCornerRadius
            )
            Text(mode.title)
        }
    }

    private func toolbarIconName(_ mode: MKVToolsSubmode) -> String {
        switch mode {
        case .mkvForge: MKVToolsChrome.mkvForgeToolbarIcon
        case .cueFlux: MKVToolsChrome.cueFluxToolbarIcon
        }
    }
}

struct SectionIcon: View {
    var name: String
    var pointSize: Double
    var cornerRadius: Double

    var body: some View {
        Image(name)
            .resizable()
            .interpolation(.high)
            .frame(width: pointSize, height: pointSize)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}
