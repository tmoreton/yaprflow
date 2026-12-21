import AppKit
import SwiftUI

struct MeetingTimerLabel: View {
    @ObservedObject private var clock = MeetingSessionController.shared.clock

    var body: some View {
        Text(MeetingTranscriptTimestamp.string(for: clock.elapsed)).monospacedDigit()
    }
}

/// Only the optional editor takes focus. Closing it never ends capture.
struct MeetingNotesView: View {
    @ObservedObject private var session = MeetingSessionController.shared
    @State private var showTranscript = false
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Meeting title", text: Binding(
                    get: { session.meeting.title }, set: session.updateTitle
                ))
                .font(.title3.weight(.semibold))
                .textFieldStyle(.plain)
                MeetingTimerLabel().foregroundStyle(.secondary)
                Button(session.isPaused ? "Resume" : "Pause", action: session.togglePause)
                Button("Stop", role: .destructive, action: session.stop)
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .disabled(!session.phase.isCapturing)
            Divider()
            ZStack(alignment: .topLeading) {
                if session.meeting.rawNotes.isEmpty {
                    Text("Add a note…").foregroundStyle(.secondary).padding(.leading, 5)
                }
                TextEditor(text: Binding(get: { session.meeting.rawNotes }, set: session.updateRawNotes))
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .focused($editing)
                    .accessibilityLabel("Your meeting notes")
            }
            .frame(minHeight: 94)
            if let error = session.saveError {
                HStack {
                    Text(error).foregroundStyle(.red).textSelection(.enabled)
                    Button("Retry Save", action: session.retrySave)
                }
            }
            Divider()
            DisclosureGroup("Transcript", isExpanded: $showTranscript) {
                ScrollView {
                    TranscriptRows(segments: session.meeting.transcript.reversed())
                }
                .frame(minHeight: 86, maxHeight: 180)
            }
            if !showTranscript, let last = session.meeting.transcript.last {
                Text("\(last.displaySpeaker)   \(last.text)")
                    .foregroundStyle(.secondary).lineLimit(2).truncationMode(.head)
            }
        }
        .padding(18)
        .frame(minWidth: 420, minHeight: 250)
        .onAppear { editing = true }
    }
}

struct TranscriptRows: View {
    let segments: [MeetingTranscriptSegment]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 15) {
            if segments.isEmpty { Text("No speech yet").foregroundStyle(.secondary) }
            ForEach(segments) { segment in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(segment.displaySpeaker).fontWeight(.semibold)
                        Text(MeetingTranscriptTimestamp.string(for: segment.startTime))
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    Text(segment.text).textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
enum MeetingNotesWindowController {
    private static let window = FeatureWindowController(
        title: "Meeting Notes",
        contentSize: NSSize(width: 510, height: 360),
        minimumSize: NSSize(width: 440, height: 285),
        usesTransparentTitlebar: false,
        onClose: { MeetingSessionController.shared.flushChanges() }
    ) { MeetingNotesView() }

    static func show() { window.show() }
    static func close() { window.close() }
    static var isVisibleForSmokeTest: Bool { window.isVisibleForSmokeTest }
}
