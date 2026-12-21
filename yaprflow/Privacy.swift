import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var telemetry = Telemetry.shared
    #if DIRECT_DISTRIBUTION
    @ObservedObject private var updater = AppUpdater.shared
    #endif
    @State private var isShowingFeedback = false
    @State private var errorMessage: String?
    @State private var hasAccessibilityAccess = InputAutomation.hasAccessibilityAccess
    @State private var hasPostEventAccess = InputAutomation.hasPostEventAccess
    @State private var page = "General"

    var body: some View {
        VStack(spacing: 0) {
            Picker("Settings", selection: $page) {
                ForEach(["General", "Privacy", "About"], id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 300)
            .padding(.top, 15)
            Form {
                switch page {
                case "Privacy": privacy
                case "About": about
                default: general
                }
            }.formStyle(.grouped)
        }
        .frame(minWidth: 500, minHeight: 390)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hasAccessibilityAccess = InputAutomation.hasAccessibilityAccess
            hasPostEventAccess = InputAutomation.hasPostEventAccess
        }
        .sheet(isPresented: $isShowingFeedback) { FeedbackView().frame(minWidth: 620, minHeight: 600) }
        .alert("Couldn’t open the file", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) { Button("OK") { errorMessage = nil } } message: {
            Text(errorMessage ?? "Please try again.")
        }
    }

    @ViewBuilder
    private var general: some View {
        Section("Shortcuts") {
            LabeledContent("Start or stop dictation") {
                HotkeyRecorder(hotkey: appState.hotkey).frame(width: 118, height: 28)
            }
            LabeledContent("Start or stop meeting") {
                HotkeyRecorder(hotkey: appState.meetingHotkey, meeting: true).frame(width: 118, height: 28)
            }
            if let message = appState.shortcutError { Text(message).foregroundStyle(.orange) }
            if appState.hotkey.isModifierOnly && !hasAccessibilityAccess {
                Button("Allow Accessibility for dictation") { InputAutomation.requestAccessibilityAccess() }
            }
        }
        Section {
            Picker("Recording overlay", selection: $appState.overlayStyle) {
                ForEach(OverlayStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Toggle("Paste after copying dictation", isOn: autoPasteBinding)
            if appState.isAutoPasteEnabled && !hasPostEventAccess {
                Button("Allow Accessibility for auto-paste") { InputAutomation.requestPostEventAccess() }
            }
            Picker("Copied text", selection: $appState.dictationMode) {
                Text("Exact").tag(DictationMode.exact)
                Text("Clean up punctuation").tag(DictationMode.polished)
            }
            LabeledContent("Vocabulary") { Button("Open File", action: openVocabularyFile) }
        }
    }

    @ViewBuilder
    private var privacy: some View {
        Section("Audio access") {
            permissionLink("Microphone", pane: "Privacy_Microphone")
            permissionLink("Screen & System Audio", pane: "Privacy_ScreenCapture")
            Toggle("Include Mac audio in new meetings", isOn: $appState.includeMacAudio)
            Text("Meetings always use your microphone. Pause discards incoming audio while the devices remain connected.")
                .font(.callout).foregroundStyle(.secondary)
        }
        Section("On this Mac") {
            Text("Transcripts and typed notes stay on this Mac. Yaprflow doesn’t save audio.")
            HStack {
                Button("Dictations") { reveal { try AppState.shared.transcriptsDirectory() } }
                Button("Meetings") { reveal { try MeetingStore.shared.meetingsDirectory() } }
            }
        }
        if telemetry.isConfigured {
            Section {
                Toggle("Share anonymous usage counts", isOn: $telemetry.isEnabled)
                Text("Includes feature and error counts. Excludes audio, text and app names.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var about: some View {
        Section("Yaprflow") { updateSettings }
        Section {
            Button("Send Feedback") {
                Telemetry.shared.track(.featureOpened(.feedback))
                isShowingFeedback = true
            }
            Link("Privacy Policy", destination: URL(string: "https://yaprflow.com/privacy.html")!)
            Button("Acknowledgements") { AcknowledgementsWindowController.show() }
        }
    }

    private func permissionLink(_ name: String, pane: String) -> some View {
        LabeledContent(name) {
            Button("Open Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    private func reveal(_ location: () throws -> URL) {
        do { NSWorkspace.shared.open(try location()) }
        catch { errorMessage = error.localizedDescription }
    }

    private var autoPasteBinding: Binding<Bool> {
        Binding(
            get: { appState.isAutoPasteEnabled },
            set: { isEnabled in
                appState.isAutoPasteEnabled = isEnabled
                if isEnabled {
                    InputAutomation.requestPostEventAccess()
                    hasPostEventAccess = InputAutomation.hasPostEventAccess
                }
            }
        )
    }

    @ViewBuilder
    private var updateSettings: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Version \(appVersion)")
                        .font(.callout.weight(.medium))
                    #if DIRECT_DISTRIBUTION
                    Text("Free download from yaprflow.com")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    #else
                    Text("Updates are installed through the Mac App Store.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    #endif
                }
                Spacer()
                #if DIRECT_DISTRIBUTION
                Button("Check Now") {
                    updater.checkForUpdates()
                }
                .accessibilityLabel("Check for updates now")
                .disabled(!updater.canCheckForUpdates)
                #endif
            }
            .padding(.vertical, 9)

            #if DIRECT_DISTRIBUTION
            Divider()

            Toggle(isOn: automaticUpdatesBinding) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Automatic updates")
                        .font(.callout.weight(.medium))
                    Text("Check for and download new versions automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .padding(.vertical, 9)
            #endif
        }
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        guard let version else { return "Unknown" }
        return build.map { "\(version) (\($0))" } ?? version
    }

    #if DIRECT_DISTRIBUTION
    private var automaticUpdatesBinding: Binding<Bool> {
        Binding(
            get: {
                updater.automaticallyChecksForUpdates
                    && updater.automaticallyDownloadsUpdates
            },
            set: { enabled in
                if enabled {
                    updater.setAutomaticallyChecksForUpdates(true)
                    updater.setAutomaticallyDownloadsUpdates(true)
                } else {
                    updater.setAutomaticallyDownloadsUpdates(false)
                    updater.setAutomaticallyChecksForUpdates(false)
                }
            }
        )
    }
    #endif

    private func openVocabularyFile() {
        do {
            NSWorkspace.shared.open(try appState.vocabularyFileURL())
        } catch {
            errorMessage = error.localizedDescription
        }
    }

}

@MainActor
enum SettingsWindowController {
    private static let window = FeatureWindowController(
        title: "Settings",
        contentSize: NSSize(width: 560, height: 465),
        minimumSize: NSSize(width: 520, height: 430),
        usesTransparentTitlebar: false
    ) {
        SettingsView()
    }

    static func show() {
        Telemetry.shared.track(.featureOpened(.settings))
        window.show()
    }

    static var isVisibleForSmokeTest: Bool { window.isVisibleForSmokeTest }
    static var isKeyForSmokeTest: Bool { window.isKeyForSmokeTest }
}

@MainActor
private enum AcknowledgementsWindowController {
    private static let window = FeatureWindowController(
        title: "Acknowledgements",
        contentSize: NSSize(width: 640, height: 620),
        minimumSize: NSSize(width: 520, height: 420)
    ) {
        AcknowledgementsView()
    }

    static func show() {
        window.show()
    }
}

private struct AcknowledgementsView: View {
    private let contents: String = {
        guard let url = Bundle.main.url(forResource: "Acknowledgements", withExtension: "txt"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else {
            return "Acknowledgements could not be loaded."
        }
        return text
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            FeatureWindowHeader(
                symbolName: "doc.text.fill",
                title: "Acknowledgements",
                subtitle: "Third-party software and model licenses bundled with Yaprflow.",
                accent: .blue,
                badge: "Licenses",
                badgeSymbol: "checkmark.seal.fill"
            )

            ScrollView {
                Text(contents)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .background(
                Color(nsColor: .textBackgroundColor),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
