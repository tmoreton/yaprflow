import SwiftUI

@MainActor
enum NotchOverlayLayout {
    static func size(for status: TranscriptionStatus) -> CGSize {
        let session = MeetingSessionController.shared
        let captions = AppState.shared.overlayStyle == .phrase
        switch session.phase {
        case .recording, .paused:
            let showWaveform = AppState.shared.overlayStyle == .waveform && !session.isPaused
            return CGSize(width: showWaveform ? 514 : 436, height: captions && !session.isPaused ? 72 : 44)
        case .preparing: return CGSize(width: 338, height: 44)
        case .finalizing: return CGSize(width: 220, height: 42)
        case .complete: return CGSize(width: 238, height: 42)
        case .failed: return CGSize(width: 468, height: 76)
        case .idle: break
        }
        switch status {
        case .listening: return CGSize(width: captions ? 340 : 300, height: captions ? 68 : 42)
        case .copied, .pasted:
            return CGSize(width: AppState.shared.longDictationURL == nil ? 208 : 312, height: 38)
        case .idle, .finishing: return CGSize(width: 208, height: 38)
        case .preparing: return CGSize(width: 260, height: 38)
        case .error: return CGSize(width: 420, height: 60)
        }
    }
}

struct NotchOverlayView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var session = MeetingSessionController.shared

    var body: some View {
        let size = NotchOverlayLayout.size(for: state.status)
        VStack(alignment: .leading, spacing: 5) {
            switch session.phase {
            case .idle: dictation
            case .recording, .paused: meeting
            case let .preparing(message):
                HStack {
                    busy(message)
                    Spacer()
                    Button("Cancel", action: session.cancelPreparation)
                }
            case let .finalizing(message): busy(message)
            case .complete:
                HStack {
                    Label("Meeting saved", systemImage: "checkmark.circle.fill")
                    Spacer()
                    Button("Open") {
                        LibraryWindowController.show(meeting: session.meeting.id)
                        session.dismissResult()
                    }
                    closeResult
                }
            case let .failed(message):
                VStack(alignment: .leading, spacing: 4) {
                    Text(message).lineLimit(2).font(.system(size: 12))
                    HStack {
                        if session.saveError != nil {
                            Button("Retry Save", action: session.retrySave)
                        } else {
                            if state.status == .listening {
                                Text("Still dictating").foregroundStyle(.orange)
                            } else if session.meeting.endedAt != nil {
                                Button("Open") { LibraryWindowController.show(meeting: session.meeting.id) }
                            } else {
                                Button("Retry") { session.toggle() }
                                if !session.microphoneOnly && !session.needsMicrophoneAccess {
                                    Button("Mic Only") { session.start(microphoneOnly: true) }
                                }
                            }
                            if session.meeting.endedAt == nil {
                                Button("Audio Access", action: session.openAudioSettings)
                            }
                            Spacer()
                            closeResult
                        }
                    }
                }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .padding(.horizontal, 13)
        .frame(width: size.width, height: size.height, alignment: .leading)
        .background(.black.opacity(0.95), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private var closeResult: some View {
        Button(action: session.dismissResult) { Image(systemName: "xmark") }
            .accessibilityLabel("Dismiss")
    }

    private var meeting: some View {
        Group {
            HStack(spacing: 9) {
                Image(systemName: session.isPaused ? "pause.fill" : "circle.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(session.isPaused ? .orange : .red)
                Text(session.isPaused ? "Paused" : "Meeting")
                MeetingTimerLabel()
                Text(session.microphoneOnly ? "Mic only" : "Mic + Mac")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                if state.overlayStyle == .waveform && !session.isPaused {
                    LiveAudioLevelWaveform(level: state.audioLevel).frame(width: 76)
                }
                Spacer(minLength: 0)
                if session.saveError != nil {
                    Button("Retry Save", action: session.retrySave).tint(.orange)
                } else {
                    Button("Notes") { MeetingNotesWindowController.show() }
                }
                Button(session.isPaused ? "Resume" : "Pause", action: session.togglePause)
                Button("Stop", action: session.stop).tint(.red)
            }
            .lineLimit(1)
            if state.overlayStyle == .phrase && !session.isPaused {
                if let last = session.meeting.transcript.last {
                    caption(last.displaySpeaker, last.text)
                } else {
                    caption("", "Listening…")
                }
            }
        }
    }

    @ViewBuilder
    private var dictation: some View {
        switch state.status {
        case .listening:
            HStack(spacing: 9) {
                Circle().fill(.red).frame(width: 8, height: 8).modifier(RecordingPulse())
                Text("Dictation")
                LiveAudioLevelWaveform(level: state.audioLevel)
                    .frame(maxWidth: .infinity)
                Button { MeetingSessionController.shared.toggle() } label: {
                    Image(systemName: "person.2.fill")
                }
                .help("Add Mac audio and save as a meeting")
                .accessibilityLabel("Add Mac audio")
                Button("Stop") { TranscriptionController.shared.toggle() }
            }
            if state.overlayStyle == .phrase {
                caption("", state.lastPhrase.isEmpty ? "Listening…" : state.lastPhrase)
            }
        case let .preparing(message): busy(message)
        case .finishing: busy("Finishing dictation…")
        case .copied, .pasted:
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(state.status == .pasted ? "Pasted" : "Copied to clipboard")
                if let url = state.longDictationURL {
                    Spacer()
                    Button("View transcript") { LibraryWindowController.show(dictation: url) }
                }
            }
        case let .error(message):
            Label(message, systemImage: "exclamationmark.triangle.fill").lineLimit(2)
        case .idle:
            EmptyView()
        }
    }

    private func caption(_ speaker: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            if !speaker.isEmpty {
                Text(speaker).font(.caption).foregroundStyle(.secondary).fixedSize()
            }
            Text(text).lineLimit(1).truncationMode(.head)
        }
        .font(.system(size: 13))
        .padding(.bottom, 3)
    }

    private func busy(_ message: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.mini)
            Text(message).lineLimit(1)
        }
    }
}

private struct LiveAudioLevelWaveform: View {
    private static let barCount = 14
    private static let minimumBarHeight: CGFloat = 3
    private static let maximumBarHeight: CGFloat = 18

    let level: Double
    @State private var history = [Double](repeating: 0, count: Self.barCount)

    var body: some View {
        HStack(spacing: 3) {
            ForEach(history.indices, id: \.self) { index in
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.72))
                    .frame(width: 2.5, height: barHeight(for: history[index]))
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.maximumBarHeight)
        .animation(.easeOut(duration: 0.12), value: history)
        .onChange(of: level) { _, newLevel in
            history.removeFirst()
            history.append(min(1, max(0, newLevel)))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Microphone audio level")
        .accessibilityValue("\(Int(min(1, max(0, level)) * 100)) percent")
    }

    private func barHeight(for sample: Double) -> CGFloat {
        Self.minimumBarHeight
            + CGFloat(sample) * (Self.maximumBarHeight - Self.minimumBarHeight)
    }
}

private struct RecordingPulse: ViewModifier {
    @State private var pulse = false

    func body(content: Content) -> some View {
        content
            .opacity(pulse ? 0.5 : 1.0)
            .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
            .onAppear { pulse = true }
    }
}
