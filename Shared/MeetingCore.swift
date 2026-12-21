import Foundation
import NaturalLanguage

nonisolated public enum MeetingSpeaker: String, Codable, CaseIterable, Sendable {
    case me
    case them
    case unknown

    public var displayName: String {
        switch self {
        case .me: "Me"
        case .them: "Them"
        case .unknown: "Speaker"
        }
    }
}

nonisolated public struct MeetingTranscriptSegment: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var speaker: MeetingSpeaker
    public var speakerName: String?
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    public var text: String

    public init(
        id: UUID = UUID(),
        speaker: MeetingSpeaker,
        speakerName: String? = nil,
        startTime: TimeInterval,
        endTime: TimeInterval,
        text: String
    ) {
        self.id = id
        self.speaker = speaker
        self.speakerName = speakerName
        self.startTime = max(0, startTime)
        self.endTime = max(startTime, endTime)
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var displaySpeaker: String {
        let trimmed = speakerName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? speaker.displayName : trimmed
    }
}

nonisolated public enum MeetingTranscriptTimestamp {
    public static func string(for interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded(.down)))
        let hours = seconds / 3_600
        let minutes = (seconds % 3_600) / 60
        let remainingSeconds = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
        }
        return String(format: "%02d:%02d", minutes, remainingSeconds)
    }
}

/// Removes Mac playback that the microphone hears a second time and keeps the
/// persisted transcript chronological. System audio is the authoritative copy
/// when the same words occur in overlapping `Me` and `Them` segments.
nonisolated public enum MeetingTranscriptReconciler {
    public static func reconcile(_ segments: [MeetingTranscriptSegment]) -> [MeetingTranscriptSegment] {
        appending(segments, to: [])
    }

    /// Previously confirmed pairs have already been checked. A late system
    /// result can still correct a microphone result, and vice versa.
    public static func appending(
        _ incoming: [MeetingTranscriptSegment],
        to confirmed: [MeetingTranscriptSegment]
    ) -> [MeetingTranscriptSegment] {
        guard !incoming.isEmpty else { return confirmed }
        var result = confirmed + incoming
        let newSystem = incoming.filter { $0.speaker == .them }.sorted(by: isEarlier)
        let allSystem = incoming.contains { $0.speaker == .me }
            ? (confirmed.filter { $0.speaker == .them } + newSystem).sorted(by: isEarlier)
            : []
        for index in result.indices where result[index].speaker == .me {
            let candidates = index < confirmed.count ? newSystem : allSystem
            for segment in candidates where overlaps(result[index], segment) {
                result[index].text = removingSystemEcho(segment.text, from: result[index].text)
            }
        }
        return result
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted(by: isEarlier)
    }

    public static func newestFirst(_ segments: [MeetingTranscriptSegment]) -> [MeetingTranscriptSegment] {
        segments.sorted {
            if $0.startTime != $1.startTime { return $0.startTime > $1.startTime }
            if $0.endTime != $1.endTime { return $0.endTime > $1.endTime }
            return $0.speaker.rawValue < $1.speaker.rawValue
        }
    }

    private struct WordToken {
        let value: String
        let range: Range<String.Index>
    }

    private struct TokenMatch {
        let microphoneIndex: Int
        let systemIndex: Int
    }

    private static func isEarlier(
        _ lhs: MeetingTranscriptSegment,
        _ rhs: MeetingTranscriptSegment
    ) -> Bool {
        if lhs.startTime != rhs.startTime { return lhs.startTime < rhs.startTime }
        if lhs.endTime != rhs.endTime { return lhs.endTime < rhs.endTime }
        return lhs.speaker.rawValue < rhs.speaker.rawValue
    }

    private static func overlaps(
        _ lhs: MeetingTranscriptSegment,
        _ rhs: MeetingTranscriptSegment
    ) -> Bool {
        let tolerance: TimeInterval = 2
        return lhs.startTime <= rhs.endTime + tolerance
            && rhs.startTime <= lhs.endTime + tolerance
    }

    private static func removingSystemEcho(_ systemText: String, from microphoneText: String) -> String {
        let microphoneTokens = tokens(in: microphoneText)
        let systemTokens = tokens(in: systemText)
        guard microphoneTokens.count >= 3, systemTokens.count >= 3 else { return microphoneText }

        // When the microphone recognizer heard a shortened or differently
        // punctuated copy of system playback, suppress the entire duplicate.
        // Include short *exact* words here: repeated fillers such as "it it it"
        // are strong evidence only in the context of several longer matches.
        let wholeEchoMatches = fuzzyOrderedMatches(
            microphoneTokens,
            systemTokens,
            includeShortExact: true
        )
        let microphoneContentCharacters = microphoneTokens
            .filter { $0.value.count >= 3 }
            .reduce(0) { $0 + $1.value.count }
        let matchedContentCharacters = wholeEchoMatches.reduce(0) { total, match in
            let count = microphoneTokens[match.microphoneIndex].value.count
            return total + (count >= 3 ? count : 0)
        }
        // Keep any distinct content word: a real local interjection can be
        // short even when most of the microphone segment is echoed playback.
        let matchedMicrophoneIndexes = Set(wholeEchoMatches.map(\.microphoneIndex))
        let unmatchedContentWords = microphoneTokens.enumerated().filter { index, token in
            token.value.count >= 3
                && !matchedMicrophoneIndexes.contains(index)
        }
        if wholeEchoMatches.count >= 3,
           matchedContentCharacters >= 15,
           unmatchedContentWords.isEmpty,
           Double(wholeEchoMatches.count) / Double(microphoneTokens.count) >= 0.72,
           microphoneContentCharacters > 0,
           Double(matchedContentCharacters) / Double(microphoneContentCharacters) >= 0.82 {
            return ""
        }

        let matches = fuzzyOrderedMatches(microphoneTokens, systemTokens)
        let groups = matchGroups(matches)
        let echoRanges = groups.compactMap { group -> Range<String.Index>? in
            guard let firstMatch = group.first, let lastMatch = group.last else { return nil }
            let microphoneSpan = lastMatch.microphoneIndex - firstMatch.microphoneIndex + 1
            let matchedCharacters = group.reduce(into: 0) { count, match in
                count += microphoneTokens[match.microphoneIndex].value.count
            }
            let coverage = Double(group.count) / Double(microphoneSpan)
            guard group.count >= 4, matchedCharacters >= 15, coverage >= 0.6 else { return nil }
            return microphoneTokens[firstMatch.microphoneIndex].range.lowerBound
                ..< microphoneTokens[lastMatch.microphoneIndex].range.upperBound
        }
        guard !echoRanges.isEmpty else { return microphoneText }

        var cleaned = microphoneText
        for range in echoRanges.reversed() {
            cleaned.removeSubrange(range)
        }
        let trimming = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
        let remainder = cleaned
            .split(whereSeparator: \Character.isWhitespace)
            .filter { !$0.trimmingCharacters(in: .punctuationCharacters).isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: trimming)
        return TranscriptSegments.capitalizingFirstLetter(in: remainder)
    }

    /// Finds an ordered token alignment while tolerating the small spelling
    /// changes and omissions produced when two recognizers hear the same audio.
    private static func fuzzyOrderedMatches(
        _ microphoneTokens: [WordToken],
        _ systemTokens: [WordToken],
        includeShortExact: Bool = false
    ) -> [TokenMatch] {
        var lengths = Array(
            repeating: [Int](repeating: 0, count: systemTokens.count + 1),
            count: microphoneTokens.count + 1
        )
        for microphoneIndex in 1...microphoneTokens.count {
            for systemIndex in 1...systemTokens.count {
                if tokensAreSimilar(
                    microphoneTokens[microphoneIndex - 1].value,
                    systemTokens[systemIndex - 1].value,
                    includeShortExact: includeShortExact
                ) {
                    lengths[microphoneIndex][systemIndex] = lengths[microphoneIndex - 1][systemIndex - 1] + 1
                } else {
                    lengths[microphoneIndex][systemIndex] = max(
                        lengths[microphoneIndex - 1][systemIndex],
                        lengths[microphoneIndex][systemIndex - 1]
                    )
                }
            }
        }

        var microphoneIndex = microphoneTokens.count
        var systemIndex = systemTokens.count
        var matches: [TokenMatch] = []
        while microphoneIndex > 0, systemIndex > 0 {
            if tokensAreSimilar(
                microphoneTokens[microphoneIndex - 1].value,
                systemTokens[systemIndex - 1].value,
                includeShortExact: includeShortExact
            ), lengths[microphoneIndex][systemIndex] == lengths[microphoneIndex - 1][systemIndex - 1] + 1 {
                matches.append(TokenMatch(
                    microphoneIndex: microphoneIndex - 1,
                    systemIndex: systemIndex - 1
                ))
                microphoneIndex -= 1
                systemIndex -= 1
            } else if lengths[microphoneIndex - 1][systemIndex] >= lengths[microphoneIndex][systemIndex - 1] {
                microphoneIndex -= 1
            } else {
                systemIndex -= 1
            }
        }
        return matches.reversed()
    }

    /// Echo words should occupy a dense span in the microphone transcript.
    /// A gap of more than three microphone words starts a separate candidate,
    /// preventing unrelated words elsewhere in the segment from being removed.
    private static func matchGroups(_ matches: [TokenMatch]) -> [[TokenMatch]] {
        matches.reduce(into: [[TokenMatch]]()) { groups, match in
            if let previous = groups.last?.last,
               match.microphoneIndex - previous.microphoneIndex <= 3 {
                groups[groups.count - 1].append(match)
            } else {
                groups.append([match])
            }
        }
    }

    private static func tokensAreSimilar(
        _ lhs: String,
        _ rhs: String,
        includeShortExact: Bool = false
    ) -> Bool {
        if lhs == rhs { return includeShortExact || lhs.count >= 3 }
        let minimumLength = min(lhs.count, rhs.count)
        guard minimumLength >= 4 else { return false }
        if lhs.commonPrefix(with: rhs).count >= 4 { return true }
        guard lhs.first == rhs.first else { return false }
        return editDistance(lhs, rhs) <= 2
    }

    private static func editDistance(_ lhs: String, _ rhs: String) -> Int {
        let left = Array(lhs)
        let right = Array(rhs)
        var previous = Array(0...right.count)
        for (leftIndex, leftCharacter) in left.enumerated() {
            var current = [leftIndex + 1] + [Int](repeating: 0, count: right.count)
            for (rightIndex, rightCharacter) in right.enumerated() {
                current[rightIndex + 1] = min(
                    current[rightIndex] + 1,
                    previous[rightIndex + 1] + 1,
                    previous[rightIndex] + (leftCharacter == rightCharacter ? 0 : 1)
                )
            }
            previous = current
        }
        return previous[right.count]
    }

    private static func tokens(in text: String) -> [WordToken] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        var result: [WordToken] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let normalized = String(text[range])
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                .filter { $0.isLetter || $0.isNumber || $0 == "'" }
            if !normalized.isEmpty {
                result.append(WordToken(value: normalized, range: range))
            }
            return true
        }
        return result
    }
}

nonisolated public struct MeetingAttendee: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var email: String?

    public init(id: UUID = UUID(), name: String, email: String? = nil) {
        self.id = id
        self.name = name
        self.email = email
    }
}

/// Legacy fields are decoded and round-tripped so editing a 5.2 record preserves its notes.
nonisolated public enum MeetingInsightKind: String, Codable, CaseIterable, Sendable {
    case summary
    case decision
    case actionItem
    case openQuestion
    case keyDetail

    public var displayName: String {
        switch self {
        case .summary: "Key points"
        case .decision: "Decisions"
        case .actionItem: "Action items"
        case .openQuestion: "Open questions"
        case .keyDetail: "Key details"
        }
    }
}

nonisolated public struct MeetingInsight: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var kind: MeetingInsightKind
    public var text: String
    public var owner: String?
    public var dueDate: String?
    public var citationSegmentIDs: [UUID]

    public init(
        id: UUID = UUID(),
        kind: MeetingInsightKind,
        text: String,
        owner: String? = nil,
        dueDate: String? = nil,
        citationSegmentIDs: [UUID] = []
    ) {
        self.id = id
        self.kind = kind
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.owner = owner
        self.dueDate = dueDate
        self.citationSegmentIDs = citationSegmentIDs
    }
}

nonisolated public struct MeetingGeneratedNotes: Codable, Hashable, Sendable {
    public var suggestedTitle: String?
    public var overview: String
    public var insights: [MeetingInsight]
    public var followUpEmail: String
    public var generatedAt: Date

    public init(
        suggestedTitle: String? = nil,
        overview: String = "",
        insights: [MeetingInsight] = [],
        followUpEmail: String = "",
        generatedAt: Date = Date()
    ) {
        let normalizedTitle = suggestedTitle?
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'`*_# "))
        self.suggestedTitle = normalizedTitle.flatMap { $0.isEmpty ? nil : String($0.prefix(80)) }
        self.overview = overview.trimmingCharacters(in: .whitespacesAndNewlines)
        self.insights = insights.filter { !$0.text.isEmpty }
        self.followUpEmail = followUpEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        self.generatedAt = generatedAt
    }
}

nonisolated public struct MeetingRecord: Codable, Identifiable, Hashable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public let id: UUID
    public var title: String
    public var startedAt: Date
    public var endedAt: Date?
    public var attendees: [MeetingAttendee]
    public var rawNotes: String
    public var transcript: [MeetingTranscriptSegment]
    // Keep the existing export schema readable by previous versions.
    public var templateID: String
    public var generatedNotes: MeetingGeneratedNotes?

    public init(
        version: Int = MeetingRecord.currentVersion,
        id: UUID = UUID(),
        title: String,
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        attendees: [MeetingAttendee] = [],
        rawNotes: String = "",
        transcript: [MeetingTranscriptSegment] = [],
        templateID: String = "structured-brief",
        generatedNotes: MeetingGeneratedNotes? = nil
    ) {
        self.version = version
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.attendees = attendees
        self.rawNotes = rawNotes
        self.transcript = transcript
        self.templateID = templateID
        self.generatedNotes = generatedNotes
    }

    public var plainTranscript: String {
        transcript.map { segment in
            "[\(MeetingTranscriptTimestamp.string(for: segment.startTime))] \(segment.displaySpeaker): \(segment.text)"
        }.joined(separator: "\n")
    }

}

nonisolated public enum MeetingMarkdownRenderer {
    public static func render(_ meeting: MeetingRecord) -> String {
        var sections: [String] = [
            "# \(meeting.title)",
            "",
            "Started: \(meeting.startedAt.formatted(date: .long, time: .shortened))",
        ]

        if !meeting.attendees.isEmpty {
            sections.append("Attendees: \(meeting.attendees.map(\.name).joined(separator: ", "))")
        }

        if let generated = meeting.generatedNotes {
            sections.append(contentsOf: ["", "## Overview", "", generated.overview])
            for kind in MeetingInsightKind.allCases {
                let insights = generated.insights.filter { $0.kind == kind }
                guard !insights.isEmpty else { continue }
                sections.append(contentsOf: ["", "## \(kind.displayName)", ""])
                for insight in insights {
                    var suffix: [String] = []
                    if let owner = insight.owner, !owner.isEmpty { suffix.append("Owner: \(owner)") }
                    if let dueDate = insight.dueDate, !dueDate.isEmpty { suffix.append("Due: \(dueDate)") }
                    if !insight.citationSegmentIDs.isEmpty {
                        suffix.append("Evidence: " + insight.citationSegmentIDs.map { "[\($0.uuidString)]" }.joined(separator: " "))
                    }
                    sections.append("- \(insight.text)" + (suffix.isEmpty ? "" : " (\(suffix.joined(separator: "; ")))") )
                }
            }
            if !generated.followUpEmail.isEmpty {
                sections.append(contentsOf: ["", "## Follow-up email", "", generated.followUpEmail])
            }
        }

        if !meeting.rawNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append(contentsOf: ["", "## Your notes", "", meeting.rawNotes])
        }

        sections.append(contentsOf: ["", "## Transcript", ""])
        for segment in meeting.transcript {
            sections.append("- [\(MeetingTranscriptTimestamp.string(for: segment.startTime))] **\(segment.displaySpeaker):** \(segment.text) {#\(segment.id.uuidString)}")
        }
        return sections.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }
}
