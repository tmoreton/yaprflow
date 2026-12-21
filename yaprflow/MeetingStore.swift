import Combine
import Foundation

extension Notification.Name {
    static let yaprflowMeetingsChanged = Notification.Name("yaprflow.meetings.changed")
}

@MainActor
final class MeetingStore: ObservableObject {
    static let shared = MeetingStore()

    private let fileManager: FileManager
    private let rootOverride: URL?

    init(fileManager: FileManager = .default, rootOverride: URL? = nil) {
        self.fileManager = fileManager
        self.rootOverride = rootOverride ?? Self.audioSmokeTestRoot()
    }

    private static func audioSmokeTestRoot() -> URL? {
        if ProcessInfo.processInfo.arguments.contains("--smoke-test-meeting-notes") {
            return FileManager.default.temporaryDirectory.appendingPathComponent("meeting-smoke-\(UUID().uuidString)")
        }
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("--smoke-test-meeting-audio") else {
            return nil
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent(
            "yaprflow-meeting-audio-smoke-\(ProcessInfo.processInfo.processIdentifier)",
            isDirectory: true
        )
        #else
        return nil
        #endif
    }

    // The capture path must never open or enumerate the rest of the Library.
    @discardableResult
    func save(_ meeting: MeetingRecord, notify: Bool = true) throws -> URL {
        let saved = try diskStore().save(meeting, alreadyReconciled: true)
        if notify {
            NotificationCenter.default.post(name: .yaprflowMeetingsChanged, object: meeting.id)
        }
        return saved.exportURL
    }

    func exportURL(for meeting: MeetingRecord) throws -> URL {
        try diskStore().exportURL(for: meeting)
    }

    /// Removes both durable representations of a meeting. Production files are
    /// moved to the Trash so an accidental deletion remains recoverable.
    func delete(_ meeting: MeetingRecord) throws {
        let urls = try diskStore().fileURLs(for: meeting.id)
        try discardFileIfPresent(at: urls.markdown)
        try discardFileIfPresent(at: urls.json)
        NotificationCenter.default.post(name: .yaprflowMeetingsChanged, object: meeting.id)
    }

    func meetingsDirectory() throws -> URL {
        let root: URL
        if let rootOverride {
            root = rootOverride
        } else {
            guard let applicationSupport = fileManager.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first else {
                throw CocoaError(.fileNoSuchFile)
            }
            root = applicationSupport
                .appendingPathComponent("Yaprflow", isDirectory: true)
                .appendingPathComponent("Meetings", isDirectory: true)
        }
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func diskStore() throws -> MeetingRecordDiskStore {
        MeetingRecordDiskStore(
            directory: try meetingsDirectory(),
            fileManager: fileManager
        )
    }

    static func runPersistenceSmokeTest() -> Bool {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("yaprflow-meeting-smoke-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            let store = MeetingStore(rootOverride: directory)
            let segment = MeetingTranscriptSegment(
                speaker: .me,
                startTime: 0,
                endTime: 2,
                text: "Persistence smoke test"
            )
            let meeting = MeetingRecord(title: "Smoke test", transcript: [segment])
            let markdownURL = try store.save(meeting)
            let records = try store.diskStore().load().meetings
            let jsonURL = directory.appendingPathComponent(meeting.id.uuidString).appendingPathExtension("json")
            let persisted = records.first?.transcript.first == segment
                && FileManager.default.fileExists(atPath: jsonURL.path)
                && FileManager.default.fileExists(atPath: markdownURL.path)
            guard persisted else { return false }
            try store.delete(meeting)
            return try store.diskStore().load().meetings.isEmpty
                && !FileManager.default.fileExists(atPath: jsonURL.path)
                && !FileManager.default.fileExists(atPath: markdownURL.path)
        } catch {
            return false
        }
    }

    private func discardFileIfPresent(at url: URL) throws {
        guard fileManager.fileExists(atPath: url.path) else { return }
        if rootOverride != nil {
            try fileManager.removeItem(at: url)
        } else {
            var resultingURL: NSURL?
            try fileManager.trashItem(at: url, resultingItemURL: &resultingURL)
        }
    }
}
