import AppKit
import SwiftUI

struct FeatureWindowHeader: View {
    let symbolName: String
    let title: String
    let subtitle: String
    let accent: Color
    let badge: String
    let badgeSymbol: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbolName)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 40, height: 40)
                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title2.weight(.semibold))
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            Label(badge, systemImage: badgeSymbol)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }
}

struct FeatureCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(14)
            .background(
                Color(nsColor: .controlBackgroundColor),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
            }
    }
}

@MainActor
final class FeatureWindowController: NSObject, NSWindowDelegate {
    private let title: String
    private let contentSize: NSSize
    private let minimumSize: NSSize
    private let usesTransparentTitlebar: Bool
    private let makeContent: () -> AnyView
    private let onClose: () -> Void
    private var window: NSWindow?

    init<Content: View>(
        title: String,
        contentSize: NSSize,
        minimumSize: NSSize,
        usesTransparentTitlebar: Bool = true,
        onClose: @escaping () -> Void = {},
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.onClose = onClose
        self.contentSize = contentSize
        self.minimumSize = minimumSize
        self.usesTransparentTitlebar = usesTransparentTitlebar
        self.makeContent = { AnyView(content()) }
        super.init()
    }

    func show() {
        if let window {
            present(window)
            return
        }

        let hostingController = NSHostingController(rootView: makeContent())
        let newWindow = NSWindow(contentViewController: hostingController)
        newWindow.setContentSize(contentSize)
        newWindow.minSize = minimumSize
        newWindow.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        newWindow.title = title
        newWindow.titleVisibility = usesTransparentTitlebar ? .hidden : .visible
        newWindow.titlebarAppearsTransparent = usesTransparentTitlebar
        newWindow.isMovableByWindowBackground = usesTransparentTitlebar
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.center()

        window = newWindow
        present(newWindow)
    }

    func close() { window?.close() }

    var isVisibleForSmokeTest: Bool { window?.isVisible == true }
    var isKeyForSmokeTest: Bool { window?.isKeyWindow == true }

    private func present(_ window: NSWindow) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
        window = nil
        Task { @MainActor in
            await Task.yield()

            let hasAnotherVisibleWindow = NSApp.windows.contains { candidate in
                candidate.isVisible && candidate.canBecomeKey
            }
            if !hasAnotherVisibleWindow {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}
