import AppKit
import Combine
import SwiftUI

@MainActor
private final class LibraryNavigation: ObservableObject {
    static let shared = LibraryNavigation()
    @Published var requestedURL: URL?
    @Published var requestedMeeting: UUID?
    @Published var revision = 0
    var lastSelection: URL?

    func open(meeting: UUID?, dictation: URL?) {
        requestedMeeting = meeting
        requestedURL = dictation
        revision += 1
    }
}

struct LibraryView: View {
    @ObservedObject private var navigation = LibraryNavigation.shared
    @State private var index = LibraryIndex()
    @State private var entries: [LibraryEntry] = []
    @State private var results: [LibraryEntry] = []
    @State private var selected: URL?
    @State private var search = ""
    @State private var document: LibraryDocument?
    @State private var loading = true
    @State private var notice: String?
    @State private var documentURL: URL?
    @State private var deleting: LibraryDocument?
    @State private var confirmDelete = false
    @State private var pendingChanges: Set<URL>?
    @State private var readRevision = 0
    private struct Selection: Equatable {
        let url: URL?
        let revision: Int
    }
    @State private var editing: MeetingRecord?
    @State private var copied = false
    @State private var version = 0
    @State private var resultVersion = 0

    private var current: LibraryEntry? { results.first { $0.id == selected } }

    var body: some View {
        HSplitView {
            VStack(spacing: 8) {
                TextField("Search Library", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal, 10)
                    .padding(.top, 12)
                sidebar
                Divider()
                HStack {
                    Button { SettingsWindowController.show() } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(",", modifiers: .command)
                    Spacer()
                }.padding(.horizontal, 14).padding(.bottom, 12)
            }.frame(minWidth: 200, idealWidth: 244, maxWidth: 276)
            VStack(alignment: .leading, spacing: 0) {
                if let notice {
                    HStack {
                        Text(notice).font(.callout).textSelection(.enabled)
                        Spacer()
                        Button("Dismiss") { self.notice = nil }
                    }.padding()
                }
                if let current, let document, current.id == documentURL {
                    detail(current, document)
                } else if loading || (current != nil && notice == nil) {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView(
                        search.isEmpty ? "Your Library" : "No matches",
                        systemImage: search.isEmpty ? "books.vertical" : "magnifyingglass",
                        description: Text(search.isEmpty
                            ? "Finished dictations and meetings appear here."
                            : "Try another name or phrase.")
                    )
                }
            }.frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 640, minHeight: 400)
        .task(id: version) { await scan() }
        .task(id: resultVersion) { await filter() }
        .task(id: Selection(url: selected, revision: readRevision)) { await readSelection() }
        .onChange(of: search) { resultVersion += 1 }
        .onChange(of: navigation.revision) {
            if navigation.requestedMeeting != nil || navigation.requestedURL != nil { search = "" }
            reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: .yaprflowMeetingsChanged)) { note in
            guard let id = note.object as? UUID,
                  let folder = try? MeetingStore.shared.meetingsDirectory() else { return reload() }
            reload(folder.appendingPathComponent(id.uuidString).appendingPathExtension("json"))
        }
        .onReceive(NotificationCenter.default.publisher(for: .yaprflowTranscriptArchiveChanged)) {
            reload($0.object as? URL)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if editing == nil { reload() }
        }
        .confirmationDialog("Move this item to the Trash?", isPresented: $confirmDelete) {
            Button("Move to Trash", role: .destructive) { deleteSelection() }
            Button("Cancel", role: .cancel) { deleting = nil }
        }
        .sheet(item: $editing) { record in
            MeetingEditor(meeting: record) { saved in
                try MeetingStore.shared.save(saved)
                navigation.open(meeting: saved.id, dictation: nil)
                editing = nil
            }
        }
    }

    private var sidebar: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(results) { entry in
                        Button { selected = entry.id } label: {
                            HStack(spacing: 9) {
                                Image(systemName: entry.isMeeting ? "person.2.fill" : "mic.fill")
                                    .frame(width: 20).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.title).fontWeight(.medium).lineLimit(1)
                                    Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(9)
                            .contentShape(Rectangle())
                            .background(entry.id == selected ? Color.accentColor.opacity(0.18) : .clear,
                                        in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel((entry.isMeeting ? "Meeting, " : "Dictation, ") + entry.title)
                        .accessibilityValue(entry.date.formatted())
                        .accessibilityAddTraits(selected == entry.id ? .isSelected : [])
                        .id(entry.id)
                    }
                }.padding(.horizontal, 8)
            }
            .focusable()
            .onMoveCommand { direction in
                guard let index = results.firstIndex(where: { $0.id == selected }) else { return }
                let next = index + (direction == .down ? 1 : direction == .up ? -1 : 0)
                if results.indices.contains(next) { selected = results[next].id }
            }
            .onChange(of: selected) {
                if let selected { scroll.scrollTo(selected) }
            }
        }
    }

    private func reload(_ url: URL? = nil) {
        if let url { pendingChanges?.insert(url) } else { pendingChanges = nil }
        version += 1
    }

    private func scan() async {
        do {
            let session = MeetingSessionController.shared
            let (items, issues) = try await index.scan(
                meetings: MeetingStore.shared.meetingsDirectory(),
                dictations: AppState.shared.transcriptsDirectory(),
                excluding: session.isBusy || session.saveError != nil ? session.meeting.id : nil,
                changes: pendingChanges
            )
            try Task.checkCancellation()
            pendingChanges = []
            entries = items
            if issues > 0 { notice = "Some records couldn’t be opened. Check the Recovery folder for damaged meetings." }
            resultVersion += 1
        } catch is CancellationError {
        } catch {
            notice = error.localizedDescription
            loading = false
        }
    }

    private func filter() async {
        do {
            guard pendingChanges?.isEmpty == true else { return }
            if !search.isEmpty { try await Task.sleep(for: .milliseconds(180)) }
            let matches = try await index.search(search, in: entries)
            try Task.checkCancellation()
            results = matches
            let request = navigation.requestedURL.flatMap { url in
                matches.first(where: { !$0.isMeeting && $0.id.lastPathComponent == url.lastPathComponent })?.id
            } ?? navigation.requestedMeeting.flatMap { id in
                matches.first(where: { $0.meetingID == id })?.id
            }
            let wanted = request ?? selected ?? navigation.lastSelection
            selected = matches.first(where: { $0.id == wanted })?.id ?? matches.first?.id
            navigation.requestedMeeting = nil
            navigation.requestedURL = nil
            readRevision += 1
            loading = false
        } catch is CancellationError {
        } catch {
            notice = error.localizedDescription
            loading = false
        }
    }

    private func readSelection() async {
        guard let entry = current else { document = nil; return }
        if navigation.lastSelection != entry.id { document = nil; copied = false }
        navigation.lastSelection = entry.id
        do {
            let value = try await index.read(entry)
            try Task.checkCancellation()
            guard entry.id == selected else { return }
            documentURL = entry.id
            document = value
        } catch is CancellationError {
        } catch {
            guard entry.id == selected else { return }
            if error is DecodingError, entry.isMeeting {
                if let issue = try? await index.recover(entry) {
                    notice = "Couldn’t open " + issue.fileName + ". " + issue.reason
                    if !FileManager.default.fileExists(atPath: entry.id.path) { reload(entry.id) }
                    document = nil
                    return
                }
            }
            document = nil
            notice = "Couldn’t read this item. " + error.localizedDescription
        }
    }

    @ViewBuilder
    private func detail(_ entry: LibraryEntry, _ doc: LibraryDocument) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title).font(.title3.bold()).lineLimit(1)
                Text((entry.isMeeting ? "Meeting · " : "Dictation · ") + entry.date.formatted(date: .long, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                let board = NSPasteboard.general
                board.clearContents()
                copied = board.setString(doc.text, forType: .string)
            }.help("Copy transcript")
            Menu {
                if case .meeting(let meeting) = doc {
                    Button("Edit Title and Notes…") { editing = meeting }
                } else {
                    Button("Save as Meeting…") {
                        editing = MeetingRecord(title: entry.title, startedAt: entry.date,
                            endedAt: entry.date, transcript: [
                                MeetingTranscriptSegment(speaker: .me, startTime: 0, endTime: 0, text: doc.text)
                            ])
                    }
                }
                Button("Reveal in Finder") { reveal(doc, url: entry.id) }
                Divider()
                Button("Delete…", role: .destructive) {
                    deleting = doc
                    confirmDelete = true
                }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel("More actions")
        }.padding(18)
        Divider()
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                switch doc {
                case let .meeting(meeting):
                    if !meeting.rawNotes.isEmpty {
                        Text(meeting.rawNotes).textSelection(.enabled)
                        Divider()
                    }
                    TranscriptRows(segments: meeting.transcript)
                    if meeting.generatedNotes != nil {
                        DisclosureGroup("Earlier notes") {
                            Text(MeetingMarkdownRenderer.render(meeting)).textSelection(.enabled)
                        }
                    }
                case let .dictation(item):
                    Text(item.transcript).textSelection(.enabled)
                    if let previous = item.automaticOutput {
                        DisclosureGroup("Earlier version") { Text(previous).textSelection(.enabled) }
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
        }.id(entry.id)
    }

    private func reveal(_ doc: LibraryDocument, url: URL) {
        do {
            var destination = url
            if case .meeting(let meeting) = doc { destination = try MeetingStore.shared.exportURL(for: meeting) }
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        } catch { notice = error.localizedDescription }
    }

    private func deleteSelection() {
        do {
            defer { deleting = nil }
            switch deleting {
            case .meeting(let meeting): try MeetingStore.shared.delete(meeting)
            case .dictation(let item):
                var trashURL: NSURL?
                try FileManager.default.trashItem(at: item.url, resultingItemURL: &trashURL)
                reload(item.url)
            case nil: return
            }
            document = nil
        } catch { notice = error.localizedDescription }
    }
}

private struct MeetingEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var meeting: MeetingRecord
    @State private var errorMessage: String?
    let save: (MeetingRecord) throws -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Title", text: $meeting.title).font(.title3)
            Text("Your notes").font(.headline)
            TextEditor(text: $meeting.rawNotes).frame(minHeight: 120)
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do { try save(meeting) } catch { errorMessage = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
                .disabled(meeting.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(20).frame(width: 430)
    }
}

@MainActor
enum LibraryWindowController {
    private static let window = FeatureWindowController(
        title: "Library",
        contentSize: NSSize(width: 800, height: 540),
        minimumSize: NSSize(width: 660, height: 440),
        usesTransparentTitlebar: false
    ) { LibraryView() }

    static func show(meeting: UUID? = nil, dictation: URL? = nil) {
        LibraryNavigation.shared.open(meeting: meeting, dictation: dictation)
        window.show()
        Telemetry.shared.track(.featureOpened(.history))
    }

    static var isVisibleForSmokeTest: Bool { window.isVisibleForSmokeTest }
}
