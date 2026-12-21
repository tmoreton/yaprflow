import Foundation

/// Exercise the native Library in a fresh temporary directory, without
/// registering shortcuts, reading preferences, or opening an audio device.
@main
struct MacLibrarySmoke {
    static func main() async throws {
        precondition(HotkeyConfig.meetingNotesHotkey.displayString == "⌘M")
        precondition(HotkeyConfig.defaultHotkey.displayString == "⌘T")
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let dictations = root.appendingPathComponent("Transcripts", isDirectory: true)
        let meetings = root.appendingPathComponent("Meetings", isDirectory: true)
        try FileManager.default.createDirectory(at: dictations, withIntermediateDirectories: true)
        let archive = MeetingRecordDiskStore(directory: meetings)
        let index = LibraryIndex()
        let draft = MeetingRecord(title: "Recording")
        var finished = MeetingRecord(title: "Review", rawNotes: "Arrange a rehearsal")
        try archive.save(draft)
        try archive.save(finished)
        let previous = dictations.appendingPathComponent("earlier.md")
        let original = """
        ---
        recorded_at: "2026-05-01T12:30:00.000Z"
        ai_title: "Earlier title"
        ---

        # Transcript

        Recorded: Friday
        Mode: Exact
        Source: Editor

        Please send the slides.
        """
        let legacy = original + TranscriptArchiveDocument.automaticOutputMarker + "Archived revision."
        try legacy.write(to: previous, atomically: true, encoding: .utf8)
        let (entries, issues) = try await index.scan(meetings: meetings, dictations: dictations, excluding: draft.id)
        precondition(issues == 0 && entries.count == 2)
        let matches = try await index.search("REHEARSAL", in: entries)
        precondition(matches.count == 1 && matches[0].meetingID == finished.id)
        let dictation = try await index.search("slides", in: entries)
        precondition(dictation.count == 1 && dictation[0].title == "Earlier title")
        guard case let .dictation(older) = try await index.read(dictation[0]) else {
            preconditionFailure("Expected a dictation")
        }
        precondition(older.transcript == "Please send the slides.")
        precondition(older.automaticOutput == "Archived revision.")

        finished.title = "Final review"
        try archive.save(finished)
        let url = archive.fileURLs(for: finished.id).json
        let (updated, _) = try await index.scan(
            meetings: meetings, dictations: dictations, excluding: draft.id, changes: [url]
        )
        precondition(updated.count == 2 && updated.contains { $0.title == finished.title })
        try FileManager.default.removeItem(at: previous)
        let (remaining, _) = try await index.scan(
            meetings: meetings, dictations: dictations, excluding: draft.id, changes: [previous]
        )
        precondition(remaining.count == 1 && remaining.first?.meetingID == finished.id)
        let damaged = meetings.appendingPathComponent("damaged.json")
        try Data("{".utf8).write(to: damaged)
        let (reopened, problems) = try await index.scan(meetings: meetings, dictations: dictations, excluding: nil)
        precondition(problems == 1 && reopened.count == 2)
        precondition(!FileManager.default.fileExists(atPath: damaged.path))
        print("YAPRFLOW_MAC_LIBRARY_SMOKE_TEST=PASS")
    }
}
