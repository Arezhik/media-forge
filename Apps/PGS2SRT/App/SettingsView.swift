import AppKit
import SwiftUI
import UserNotifications
import PGSCore

/// General, Recognition, Notifications, and Experimental. The last pane is restored next time.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SettingsPane.storageKey) private var pane = SettingsPane.general.rawValue
    @State private var notificationsOff = false

    var body: some View {
        TabView(selection: $pane) {
            GeneralSettings()
                .settingsPane()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsPane.general.rawValue)
            RecognitionSettings()
                .settingsPane()
                .tabItem { Label("Recognition", systemImage: SettingsSymbol.recognition) }
                .tag(SettingsPane.recognition.rawValue)
            NotificationsSettings(notificationsOff: notificationsOff)
                .settingsPane()
                .tabItem { Label("Notifications", systemImage: "bell") }
                .tag(SettingsPane.notifications.rawValue)
            ExperimentalSettings()
                .settingsPane()
                .tabItem { Label("Experimental", systemImage: "memorychip") }
                .tag(SettingsPane.experimental.rawValue)
        }
        .background(SettingsWindowChrome())
        .onAppear { refreshNotificationAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshNotificationAccess()
        }
    }

    private func refreshNotificationAccess() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let off: Bool
            switch settings.authorizationStatus {
            case .denied:
                off = true
            case .authorized, .provisional:
                off = settings.alertSetting == .disabled
            default:
                off = false
            }
            Task { @MainActor in
                notificationsOff = off
            }
        }
    }
}

private enum SettingsPane: String {
    static let storageKey = "settingsPane"
    case general
    case recognition
    case notifications
    case experimental
}

private enum SettingsSymbol {
    /// Fall back when `text.viewfinder` is missing on this system.
    static var recognition: String {
        if NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: nil) != nil {
            return "text.viewfinder"
        }
        return "doc.text.magnifyingglass"
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(ConversionPreferenceKey.placement) private var placement = ConversionPreferenceKey.placementNextToSource
    @AppStorage(ConversionPreferenceKey.folder) private var outputFolder = ""
    @AppStorage(ConversionPreferenceKey.existingFile) private var existingFile = ExistingSubtitleAction.overwrite.rawValue
    @AppStorage(ConversionPreferenceKey.saveTiming) private var saveTiming = SaveTiming.immediately.rawValue
    @AppStorage(ConversionPreferenceKey.chooseMKVTrack) private var chooseMKVTrack = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Save .srt files") {
                    Picker("Save .srt files", selection: $placement) {
                        Text("Next to the source file").tag(ConversionPreferenceKey.placementNextToSource)
                        Text("In a folder I choose").tag(ConversionPreferenceKey.placementFolder)
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                }
                if placement == ConversionPreferenceKey.placementFolder {
                    LabeledContent("Folder") {
                        HStack(spacing: 6) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(Color.accentColor)
                            Text(outputFolder.isEmpty ? "No folder chosen" : outputFolder)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(outputFolder.isEmpty ? .secondary : .primary)
                            Button("Choose…") { chooseFolder() }
                        }
                    }
                }
                Picker("If the .srt already exists", selection: $existingFile) {
                    Text("Overwrite it").tag(ExistingSubtitleAction.overwrite.rawValue)
                    Text("Add a number").tag(ExistingSubtitleAction.addNumber.rawValue)
                    Text("Skip that file").tag(ExistingSubtitleAction.skip.rawValue)
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("existingFilePicker")
            } header: {
                Text("Output")
            }

            Section {
                Picker("After a file is converted", selection: $saveTiming) {
                    Text("Save the .srt right away").tag(SaveTiming.immediately.rawValue)
                    Text("Hold it for review before saving").tag(SaveTiming.afterReview.rawValue)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                Text("Held files wait in the queue with a Review button. Nothing is written until you save from Review.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } header: {
                Text("After a file is converted")
            }

            Section {
                Toggle(isOn: $chooseMKVTrack) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Choose subtitle tracks for each MKV")
                        Text("PGS2SRT reads MKV files itself. MKVToolNix is only a fallback.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityIdentifier("chooseMKVTrackToggle")
            } header: {
                Text("MKV files")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("General")
        .onAppear { push() }
        .onChange(of: placement) { _ in push() }
        .onChange(of: outputFolder) { _ in push() }
        .onChange(of: existingFile) { _ in push() }
        .onChange(of: saveTiming) { _ in push() }
        .onChange(of: chooseMKVTrack) { _ in push() }
    }

    private func chooseFolder() {
        guard let path = model.chooseOutputFolder() else { return }
        outputFolder = path
        placement = ConversionPreferenceKey.placementFolder
    }

    private func push() {
        var preferences = model.preferences
        preferences.placement = placement == ConversionPreferenceKey.placementFolder
            ? .folder(outputFolder)
            : .nextToSource
        preferences.existingFile = ExistingSubtitleAction(rawValue: existingFile) ?? .overwrite
        preferences.saveTiming = SaveTiming(rawValue: saveTiming) ?? .immediately
        preferences.chooseMKVTrack = chooseMKVTrack
        model.updatePreferences(preferences)
    }
}

private struct RecognitionSettings: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(ConversionPreferenceKey.language) private var language = ConversionPreferences.defaultLanguage
    @AppStorage(ConversionPreferenceKey.concurrency) private var concurrency = ConversionPreferences.defaultConcurrency
    @AppStorage(ConversionPreferenceKey.italics) private var experimentalItalics = false
    @AppStorage(ConversionPreferenceKey.retryIfNoText) private var retryIfNoText = ConversionPreferences.defaultRetryIfNoText

    private static let retryIfNoTextHelp = "If the first pass finds no text and the picture has visible pixels, retry once. If it’s still empty, the cue stays [OCR failed]. Normal conversions take no extra pass."
    @AppStorage(ConversionPreferenceKey.flagLowConfidence) private var flagLowConfidence = true

    var body: some View {
        Form {
            Section {
                Picker("Subtitle language", selection: $language) {
                    ForEach(languageOptions, id: \.tag) { option in
                        Text(option.label).tag(option.tag)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("languagePicker")
                LabeledContent {
                    Stepper(value: $concurrency, in: 1...8) {
                        Text("\(concurrency)")
                            .monospacedDigit()
                    }
                    .accessibilityIdentifier("concurrencyStepper")
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pictures to read at once")
                        Text(ConversionPreferences.recognitionPicturesCaption(parallelFiles: model.preferences.parallelFiles))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Toggle(isOn: $retryIfNoText) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Retry if no text is found")
                        Text(Self.retryIfNoTextHelp)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityIdentifier("retryIfNoTextToggle")
                .accessibilityHint(Self.retryIfNoTextHelp)
                Toggle(isOn: $flagLowConfidence) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Flag lines below 60% confidence")
                        Text("Shown as “to check” in Review.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityIdentifier("flagLowConfidenceToggle")
            } header: {
                Text("Text")
            }

            Section {
                Toggle(isOn: $experimentalItalics) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Detect italics")
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text("Not reliable yet. Leave this off unless you'll check every italic line.")
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityIdentifier("italicsToggle")
            } header: {
                Text("Experimental")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Recognition")
        .onAppear { push() }
        .onChange(of: language) { _ in push() }
        .onChange(of: concurrency) { _ in push() }
        .onChange(of: experimentalItalics) { _ in push() }
        .onChange(of: retryIfNoText) { _ in push() }
        .onChange(of: flagLowConfidence) { _ in push() }
    }

    private var languageOptions: [(label: String, tag: String)] {
        var options = LanguageChoices.all
        if !options.contains(where: { $0.tag == language }) {
            options.append((language, language))
        }
        return options
    }

    private func push() {
        var preferences = model.preferences
        preferences.language = language
        preferences.concurrency = concurrency
        preferences.experimentalItalics = experimentalItalics
        preferences.retryIfNoText = retryIfNoText
        preferences.flagLowConfidence = flagLowConfidence
        model.updatePreferences(preferences)
    }
}

private struct ExperimentalSettings: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(ConversionPreferenceKey.metalGPU) private var metalGPU = false
    @AppStorage(ConversionPreferenceKey.parallelCues) private var parallelCues = false
    @AppStorage(ConversionPreferenceKey.parallelCuesMode) private var parallelCuesMode = ParallelScalingMode.auto.rawValue
    @AppStorage(ConversionPreferenceKey.parallelCuesCount) private var parallelCuesCount = ConversionPreferences.defaultParallelCuesCount
    @AppStorage(ConversionPreferenceKey.parallelFiles) private var parallelFiles = false
    @AppStorage(ConversionPreferenceKey.parallelFilesMode) private var parallelFilesMode = ParallelScalingMode.auto.rawValue
    @AppStorage(ConversionPreferenceKey.parallelFilesCount) private var parallelFilesCount = ConversionPreferences.defaultParallelFilesCount

    private static let diminishingReturns = "Going higher may result in diminishing returns."

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $metalGPU) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Metal GPU")
                        Text("Experimental. Off uses the current recognizer. On asks Vision to use the GPU.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityIdentifier("metalGPUSwitch")
                Toggle(isOn: $parallelCues) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Parallel cues")
                        Text("Off uses Settings › Recognition for how many pictures of one file are read together. On picks a conservative Auto count from this Mac’s performance cores, with a manual override. Metal GPU is ignored while this is on.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityIdentifier("parallelCuesSwitch")
                if parallelCues {
                    Picker("Parallel cues limit", selection: $parallelCuesMode) {
                        Text(ParallelWorkPlan.autoCueWorkersLabel(probedCores: MachineCoreProbe.performanceCores()))
                            .tag(ParallelScalingMode.auto.rawValue)
                        Text("Manual").tag(ParallelScalingMode.manual.rawValue)
                    }
                    .pickerStyle(.radioGroup)
                    .accessibilityIdentifier("parallelCuesMode")
                    if parallelCuesMode == ParallelScalingMode.manual.rawValue {
                        Stepper(value: $parallelCuesCount, in: 2...8) {
                            Text("Manual cues: \(parallelCuesCount)")
                                .monospacedDigit()
                        }
                        .accessibilityIdentifier("parallelCuesStepper")
                        Text(Self.diminishingReturns)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $parallelFiles) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Parallel files")
                        Text("Off converts one file at a time. On converts several files at once, up to a conservative Auto count for this Mac, with a manual override. Metal GPU is ignored while this is on.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityIdentifier("parallelFilesSwitch")
                if parallelFiles {
                    Picker("Parallel files limit", selection: $parallelFilesMode) {
                        Text(ParallelWorkPlan.autoFileWorkersLabel(
                            probedCores: MachineCoreProbe.performanceCores(),
                            parallelCues: parallelCues,
                            recognitionConcurrency: model.preferences.concurrency
                        ))
                            .tag(ParallelScalingMode.auto.rawValue)
                        Text("Manual").tag(ParallelScalingMode.manual.rawValue)
                    }
                    .pickerStyle(.radioGroup)
                    .accessibilityIdentifier("parallelFilesMode")
                    if parallelFilesMode == ParallelScalingMode.manual.rawValue {
                        Stepper(value: $parallelFilesCount, in: 2...4) {
                            Text("Manual files: \(parallelFilesCount)")
                                .monospacedDigit()
                        }
                        .accessibilityIdentifier("parallelFilesStepper")
                        Text(Self.diminishingReturns)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Experimental")
            } footer: {
                Text("Experimental features may change or be removed. Defaults are unchanged while these are off.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Experimental")
        .onAppear { push() }
        .onChange(of: metalGPU) { _ in push() }
        .onChange(of: parallelCues) { _ in push() }
        .onChange(of: parallelCuesMode) { _ in push() }
        .onChange(of: parallelCuesCount) { _ in push() }
        .onChange(of: parallelFiles) { _ in push() }
        .onChange(of: parallelFilesMode) { _ in push() }
        .onChange(of: parallelFilesCount) { _ in push() }
    }

    private func push() {
        var preferences = model.preferences
        preferences.experimentalMetalGPU = metalGPU
        preferences.parallelCues = parallelCues
        preferences.parallelCuesMode = ParallelScalingMode(rawValue: parallelCuesMode) ?? .auto
        preferences.parallelCuesCount = parallelCuesCount
        preferences.parallelFiles = parallelFiles
        preferences.parallelFilesMode = ParallelScalingMode(rawValue: parallelFilesMode) ?? .auto
        preferences.parallelFilesCount = parallelFilesCount
        model.updatePreferences(preferences)
    }
}

private struct NotificationsSettings: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(ConversionPreferenceKey.batchNotification) private var batchNotification = BatchNotificationPolicy.whenBatchFinishes.rawValue
    var notificationsOff: Bool

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Picker("Send a notification", selection: $batchNotification) {
                        Text("When a batch finishes").tag(BatchNotificationPolicy.whenBatchFinishes.rawValue)
                        Text("Only when something fails").tag(BatchNotificationPolicy.onlyOnFailure.rawValue)
                        Text("Never").tag(BatchNotificationPolicy.never.rawValue)
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .accessibilityIdentifier("batchNotificationPicker")
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Send a notification")
                        Text("Only when PGS2SRT isn't the active app. The alert uses the window's summary, for example \"3 done, 1 failed, 1 skipped in 2m 14s\".")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if notificationsOff && batchNotification != BatchNotificationPolicy.never.rawValue {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "bell.slash")
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Notifications are off for PGS2SRT in System Settings.")
                                    .fontWeight(.semibold)
                                Text("Turn them on to get these alerts. The summary line in the window still works.")
                            }
                        }
                        Button("Open System Settings") {
                            NotificationSettingsLink.open()
                        }
                    }
                    .font(.callout)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.yellow.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
                }
            } header: {
                Text("Notifications")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Notifications")
        .onAppear { push() }
        .onChange(of: batchNotification) { _ in push() }
    }

    private func push() {
        var preferences = model.preferences
        preferences.batchNotification = BatchNotificationPolicy(rawValue: batchNotification) ?? .whenBatchFinishes
        model.updatePreferences(preferences)
    }
}

private extension View {
    func settingsPane() -> some View {
        // Tall enough that the General pane, including the MKV switch, fits without clipping.
        frame(
            minWidth: 540,
            idealWidth: 620,
            maxWidth: 760,
            minHeight: 560,
            idealHeight: 620,
            maxHeight: 760
        )
    }
}

/// Minimize and zoom stay visible and do nothing.
private struct SettingsWindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> SettingsChromeView {
        SettingsChromeView()
    }

    func updateNSView(_ nsView: SettingsChromeView, context: Context) {
        nsView.dimButtons()
    }
}

private final class SettingsChromeView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        dimButtons()
    }

    func dimButtons() {
        guard let window else { return }
        window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        // The title bar names the selected pane. Tests find this window by identifier.
        window.identifier = NSUserInterfaceItemIdentifier("pgs2srt.settings")
        window.setAccessibilityIdentifier("pgs2srt.settings")
    }
}
