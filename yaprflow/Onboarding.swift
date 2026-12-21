import AppKit
import AVFoundation
import CoreGraphics
import SwiftUI

private enum OnboardingStep {
    case welcome
    case permissions
}

struct OnboardingView: View {
    let onComplete: () -> Void

    static let size = NSSize(width: 520, height: 520)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: OnboardingStep = .welcome
    @State private var micStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .audio)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Group {
                switch step {
                case .welcome:     welcomeScreen
                case .permissions: permissionsScreen
                }
            }
            .transition(.opacity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if step == .permissions { refreshPermissionStatuses() }
        }
    }

    #if DIRECT_DISTRIBUTION
    private let tagline = "Free offline dictation for Mac"
    #else
    private let tagline = "Offline dictation for Mac"
    #endif

    private var welcomeScreen: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage ?? NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                .resizable()
                .interpolation(.high)
                .frame(width: 112, height: 112)
                .accessibilityHidden(true)
            Text("Yaprflow")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 24)
            Text(tagline)
                .font(.system(size: 15))
                .foregroundStyle(Color.white.opacity(0.8))
                .padding(.top, 6)

            VStack(spacing: 8) {
                Text(AppState.shared.hotkey.displayString)
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                Text("Press once to speak. Press again to copy your words.")
                    .font(.callout)
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            .accessibilityElement(children: .combine)
            .padding(.top, 26)
            Spacer()
            Button {
                refreshPermissionStatuses()
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { step = .permissions }
            } label: {
                Text("Get started").frame(maxWidth: .infinity)
            }
            .buttonStyle(OnboardingButtonStyle())
            .keyboardShortcut(.defaultAction)
            .frame(width: 260)
            .padding(.bottom, 48)
        }
    }

    private var permissionsScreen: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 42))
                .foregroundStyle(.white)
                .frame(width: 92, height: 92)
                .accessibilityHidden(true)
                .background(
                    RoundedRectangle(cornerRadius: 28)
                        .fill(Color.white.opacity(0.08))
                )
            Text("Set up dictation")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.top, 24)
            Text("Only the microphone is needed for dictation.\nUse \(AppState.shared.meetingHotkey.displayString) to start a meeting with Mac audio.")
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.top, 8)

            VStack(spacing: 10) {
                permissionRow(
                    title: "Microphone",
                    detail: "Dictation and your side of meetings",
                    isGranted: micStatus == .authorized
                )
            }
            .frame(width: 390)
            .padding(.top, 22)

            Spacer()
            VStack(spacing: 12) {
                Button {
                    handlePrimaryAction()
                } label: {
                    Text(primaryButtonTitle).frame(maxWidth: .infinity)
                }
                .buttonStyle(OnboardingButtonStyle())
                .keyboardShortcut(.defaultAction)
                .frame(width: 260)

                if micStatus != .authorized {
                    Button("Set up later", action: onComplete)
                        .buttonStyle(.link)
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(.bottom, 40)
        }
    }

    private var primaryButtonTitle: String {
        if micStatus != .authorized {
            switch micStatus {
            case .denied, .restricted: return "Open Microphone Settings"
            case .notDetermined: return "Allow microphone"
            case .authorized: break
            @unknown default: return "Open Microphone Settings"
            }
        }
        return "Finish setup"
    }

    private func handlePrimaryAction() {
        if micStatus != .authorized {
            switch micStatus {
            case .authorized:
                break
            case .denied, .restricted:
                openPrivacySettings(pane: "Privacy_Microphone")
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .audio) { _ in
                    DispatchQueue.main.async { refreshPermissionStatuses() }
                }
            @unknown default:
                openPrivacySettings(pane: "Privacy_Microphone")
            }
            return
        }

        onComplete()
    }

    private func permissionRow(title: String, detail: String, isGranted: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: isGranted ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isGranted ? .green : Color.white.opacity(0.45))
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.75))
            }

            Spacer()
        }
        .padding(.horizontal, 14)
        .frame(height: 54)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityValue(isGranted ? "Allowed" : "Not allowed")
    }

    private func refreshPermissionStatuses() {
        micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    }

    private func openPrivacySettings(pane: String) {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        ) else { return }
        NSWorkspace.shared.open(url)
    }
}

private struct OnboardingButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.85 : 1.0))
            )
    }
}

@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    static let shared = OnboardingWindowController()

    private static let defaultsKey = "yaprflow.didCompleteOnboarding.v2"
    private var window: NSWindow?

    static var hasCompleted: Bool {
        UserDefaults.standard.bool(forKey: defaultsKey)
    }

    func show() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = OnboardingView(
            onComplete: { [weak self] in self?.complete() }
        )

        let hosting = NSHostingController(rootView: rootView)
        let newWindow = NSWindow(contentViewController: hosting)
        newWindow.setContentSize(OnboardingView.size)
        newWindow.styleMask = [.titled, .closable, .fullSizeContentView]
        newWindow.titlebarAppearsTransparent = true
        newWindow.titleVisibility = .hidden
        newWindow.title = ""
        newWindow.isMovableByWindowBackground = true
        newWindow.backgroundColor = .black
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.center()

        window = newWindow

        // Temporarily show the app in the Dock so the onboarding window is
        // focusable; we flip back to .accessory on completion.
        NSApp.setActivationPolicy(.regular)
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func complete() {
        UserDefaults.standard.set(true, forKey: Self.defaultsKey)
        window?.close() // windowWillClose will finish the cleanup.
    }

    // MARK: - NSWindowDelegate

    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor in
            self.window = nil
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
