import Foundation
import Testing
@testable import YaprflowCore

@Suite("Meeting capture and compatibility")
struct CaptureTests {
    @Test("Audio arriving between Pause and Resume never reaches the worker")
    func discardBeforeQueueing() {
        let gate = CaptureGate()
        var queued: [String] = []
        func receive(_ packet: String) {
            if gate.acceptsAudio { queued.append(packet) }
        }
        receive("before")
        gate.setPaused(true)
        receive("paused")
        gate.setPaused(false)
        receive("after")
        #expect(queued == ["before", "after"])
    }

    @Test("Late microphone or system packets remove echoes without losing earlier speech")
    func lateResults() {
        let old = MeetingTranscriptSegment(speaker: .me, startTime: 0, endTime: 3, text: "First agenda item.")
        let words = "Please put the review on the calendar for Thursday morning."
        let me = MeetingTranscriptSegment(speaker: .me, startTime: 18, endTime: 24, text: words)
        let them = MeetingTranscriptSegment(speaker: .them, startTime: 17, endTime: 24, text: words)
        let later = MeetingTranscriptSegment(speaker: .me, startTime: 32, endTime: 37, text: words)
        let expected = [old, them, later]
        for (first, last) in [(me, them), (them, me)] {
            let initial = MeetingTranscriptReconciler.reconcile([old, first, later])
            let combined = MeetingTranscriptReconciler.appending([last], to: initial)
            #expect(combined == expected)
            #expect(MeetingTranscriptReconciler.appending([], to: combined) == combined)
        }
    }

    @Test("An edit preserves notes from an earlier release and leaves unrelated files untouched")
    func editingOlderMeeting() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MeetingRecordDiskStore(directory: directory)
        let meeting = MeetingRecord(
            title: "Review",
            rawNotes: "Original",
            templateID: "old-format",
            generatedNotes: MeetingGeneratedNotes(overview: "Archived text")
        )
        try store.save(meeting)
        let badFile = directory.appendingPathComponent("other.json")
        try Data("{".utf8).write(to: badFile)
        let urls = store.fileURLs(for: meeting.id)
        var edited = try store.read(urls.json)
        edited.rawNotes = "Revised"
        try store.save(edited, alreadyReconciled: true)
        #expect(try store.read(urls.json) == edited)
        #expect(try store.recoverIfCorrupt(urls.json) == nil)
        let export = try String(contentsOf: urls.markdown, encoding: .utf8)
        #expect(export.contains("Archived text"))
        #expect(export.contains("Revised"))
        #expect(FileManager.default.fileExists(atPath: badFile.path))
    }

    @Test("A new record stores only the supplied text")
    func transcriptOnly() throws {
        let record = MeetingRecord(title: "Weekly meeting", rawNotes: "Follow up tomorrow.")
        let data = try JSONEncoder().encode(record)
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(fields["generatedNotes"] == nil)
        let markdown = MeetingMarkdownRenderer.render(record)
        #expect(markdown.contains("Follow up tomorrow."))
        #expect(!markdown.contains("## Overview"))
    }
}
