import Foundation

nonisolated struct LibraryEntry: Identifiable, Hashable, Sendable {
    let id: URL
    let title: String
    let date: Date
    let meetingID: UUID?
    var isMeeting: Bool { meetingID != nil }
}

nonisolated enum LibraryDocument: Sendable {
    case meeting(MeetingRecord)
    case dictation(TranscriptArchiveDocument)

    var text: String {
        switch self {
        case .meeting(let value): value.plainTranscript
        case .dictation(let value): value.transcript
        }
    }

    var searchableText: String {
        switch self {
        case .meeting(let value):
            [value.rawNotes, value.generatedNotes?.overview ?? "", value.plainTranscript].joined(separator: "\n")
        case .dictation(let value):
            [value.topic, value.generatedDescription, value.transcript].compactMap { $0 }.joined(separator: "\n")
        }
    }
}

/// Owns only sidebar metadata. Searches and reads run outside the main actor.
/// Index entries are invalidated by atomic replacements as well as in-place edits.
actor LibraryIndex {
    private struct Cached {
        let modified: Date?
        let size: Int?
        let entry: LibraryEntry
    }

    private var cache: [URL: Cached] = [:]

    nonisolated private struct Header: Decodable {
        let id: UUID
        let title: String
        let startedAt: Date
    }

    func scan(meetings: URL, dictations: URL, excluding: UUID?, changes: Set<URL>? = nil) throws -> ([LibraryEntry], Int) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var next: [URL: Cached] = changes == nil ? [:] : cache
        var issues = 0
        for (directory, ext) in [(meetings, "json"), (dictations, "md")] {
            let files: [URL]
            // Directory enumeration may return a resolved parent such as
            // /private/var while a save notification uses /var. Keep a single
            // identity for both, even when the file has already been removed.
            if let changes {
                files = changes.compactMap { changed in
                    guard changed.pathExtension.lowercased() == ext,
                          changed.deletingLastPathComponent().resolvingSymlinksInPath() == directory.resolvingSymlinksInPath()
                    else { return nil }
                    let url = directory.appendingPathComponent(changed.lastPathComponent, isDirectory: false)
                    next[url] = nil
                    return FileManager.default.fileExists(atPath: url.path) ? url : nil
                }
            } else {
                files = try FileManager.default.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
                )
            }
            for file in files where file.pathExtension.lowercased() == ext {
                try Task.checkCancellation()
                let url = directory.appendingPathComponent(file.lastPathComponent, isDirectory: false)
                do {
                    let values = try file.resourceValues(forKeys: keys)
                    guard values.isRegularFile == true, values.isSymbolicLink != true else { continue }
                    if changes == nil, let known = cache[url], known.modified != nil,
                       known.modified == values.contentModificationDate, known.size == values.fileSize {
                        next[url] = known
                        continue
                    }
                    let entry: LibraryEntry
                    if ext == "json" {
                        let header = try decoder.decode(Header.self, from: Data(contentsOf: url))
                        entry = LibraryEntry(id: url, title: header.title, date: header.startedAt, meetingID: header.id)
                    } else {
                        let doc = try TranscriptArchiveDocument.load(from: url)
                        let text = doc.transcript.prefix(80).split(whereSeparator: \.isWhitespace).joined(separator: " ")
                        entry = LibraryEntry(id: url, title: doc.generatedTitle ?? (text.isEmpty ? "Dictation" : text),
                                             date: doc.recordedAt, meetingID: nil)
                    }
                    next[url] = Cached(modified: values.contentModificationDate, size: values.fileSize, entry: entry)
                } catch is DecodingError {
                    _ = try? MeetingRecordDiskStore(directory: meetings).recoverIfCorrupt(url)
                    issues += 1
                } catch {
                    issues += 1
                }
            }
        }
        cache = next
        let items = next.values.map(\.entry).filter { excluding == nil || $0.meetingID != excluding }
        return (items.sorted { $0.date > $1.date }, issues)
    }

    func search(_ query: String, in entries: [LibraryEntry]) throws -> [LibraryEntry] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return entries }
        return try entries.filter { entry in
            try Task.checkCancellation()
            return entry.title.localizedCaseInsensitiveContains(term)
                || (try? read(entry).searchableText.localizedCaseInsensitiveContains(term)) == true
        }
    }

    func recover(_ entry: LibraryEntry) throws -> MeetingStorageIssue? {
        try MeetingRecordDiskStore(directory: entry.id.deletingLastPathComponent()).recoverIfCorrupt(entry.id)
    }

    func read(_ entry: LibraryEntry) throws -> LibraryDocument {
        if entry.isMeeting {
            let store = MeetingRecordDiskStore(directory: entry.id.deletingLastPathComponent())
            let record = try store.read(entry.id)
            guard record.id == entry.meetingID else { throw CocoaError(.fileReadCorruptFile) }
            return .meeting(record)
        }
        return .dictation(try TranscriptArchiveDocument.load(from: entry.id))
    }
}
