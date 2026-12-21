import Foundation
#if os(macOS)
import CoreML

/// A first Neural Engine compilation can be slow. Two consecutive slow loads
/// suggest that Core ML cannot reuse its cache. Also protect the next launch
/// if the process exits during native model preparation.
nonisolated struct MacSpeechComputePolicy {
    private static let fallbackKey = "speech.neuralEngineFallback"
    private static let slowLoadKey = "speech.neuralEngineSlowLoad"

    let defaults: UserDefaults
    let runtime: String

    func prepare<Value>(
        hasNeuralEngine: Bool,
        load: (MLComputeUnits) async throws -> Value
    ) async throws -> Value {
        try Task.checkCancellation()
        guard hasNeuralEngine,
              defaults.string(forKey: Self.fallbackKey) != runtime else {
            return try await load(.cpuOnly)
        }

        defaults.set(runtime, forKey: Self.fallbackKey)
        let start = ContinuousClock.now
        do {
            let value = try await load(.cpuAndNeuralEngine)
            recordSuccess(elapsed: start.duration(to: .now))
            return value
        } catch is CancellationError {
            defaults.removeObject(forKey: Self.fallbackKey)
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            return try await load(.cpuOnly)
        }
    }

    func recordSuccess(elapsed: Duration) {
        // Cached loads normally take under a second. Give slower Macs ample
        // headroom and keep the successful recognizer for this session.
        if elapsed >= .seconds(10) {
            if defaults.string(forKey: Self.slowLoadKey) == runtime {
                defaults.set(runtime, forKey: Self.fallbackKey)
                return
            }
            defaults.set(runtime, forKey: Self.slowLoadKey)
        } else {
            defaults.removeObject(forKey: Self.slowLoadKey)
        }
        defaults.removeObject(forKey: Self.fallbackKey)
    }
}
#endif

public struct BundledModelFile: Equatable, Sendable {
    public let name: String
    public let byteCount: Int64

    public init(name: String, byteCount: Int64) {
        self.name = name
        self.byteCount = byteCount
    }
}

/// Runtime names and byte-level integrity expectations shared by both apps.
/// Cryptographic verification for fetched and release assets lives in the
/// checked-in scripts/model-checksums.sha256 manifest.
public enum BundledModelInventory {
    /// Speech model shared by macOS, iPhone, and iPad.
    public static let parakeetSpeechDirectory =
        "Models/parakeet-tdt-0.6b-v3"
    public static let parakeetSpeechFiles = [
        BundledModelFile(name: "Preprocessor.mlmodelc/analytics/coremldata.bin", byteCount: 243),
        BundledModelFile(name: "Preprocessor.mlmodelc/coremldata.bin", byteCount: 486),
        BundledModelFile(name: "Preprocessor.mlmodelc/metadata.json", byteCount: 2_841),
        BundledModelFile(name: "Preprocessor.mlmodelc/model.mil", byteCount: 28_181),
        BundledModelFile(name: "Preprocessor.mlmodelc/weights/weight.bin", byteCount: 491_072),
        BundledModelFile(name: "Encoder.mlmodelc/analytics/coremldata.bin", byteCount: 243),
        BundledModelFile(name: "Encoder.mlmodelc/coremldata.bin", byteCount: 485),
        BundledModelFile(name: "Encoder.mlmodelc/metadata.json", byteCount: 2_921),
        BundledModelFile(name: "Encoder.mlmodelc/model.mil", byteCount: 959_769),
        BundledModelFile(name: "Encoder.mlmodelc/weights/weight.bin", byteCount: 445_187_200),
        BundledModelFile(name: "Decoder.mlmodelc/analytics/coremldata.bin", byteCount: 243),
        BundledModelFile(name: "Decoder.mlmodelc/coremldata.bin", byteCount: 554),
        BundledModelFile(name: "Decoder.mlmodelc/metadata.json", byteCount: 3_427),
        BundledModelFile(name: "Decoder.mlmodelc/model.mil", byteCount: 13_110),
        BundledModelFile(name: "Decoder.mlmodelc/weights/weight.bin", byteCount: 23_604_992),
        BundledModelFile(name: "JointDecision.mlmodelc/analytics/coremldata.bin", byteCount: 243),
        BundledModelFile(name: "JointDecision.mlmodelc/coremldata.bin", byteCount: 534),
        BundledModelFile(name: "JointDecision.mlmodelc/metadata.json", byteCount: 2_936),
        BundledModelFile(name: "JointDecision.mlmodelc/model.mil", byteCount: 9_723),
        BundledModelFile(name: "JointDecision.mlmodelc/weights/weight.bin", byteCount: 12_642_764),
        BundledModelFile(name: "parakeet_vocab.json", byteCount: 151_122),
    ]

    public static let voiceDetectorDirectory = "Models/silero-vad"
    public static let voiceDetectorModel =
        "silero-vad-unified-256ms-v6.0.0.mlmodelc"
}

/// Keeps streamed audio addressable by the absolute sample indexes emitted by
/// the VAD while allowing samples behind the active segment to be discarded.
/// Storage is compacted in batches so long sessions stay bounded without an
/// O(n) prefix move on every audio callback.
public struct RollingSessionAudio: Sendable {
    private var storage: [Float] = []
    private var head = 0

    public private(set) var startIndex = 0

    public init() {}

    public var endIndex: Int { startIndex + storage.count - head }
    public var isEmpty: Bool { head == storage.count }
    public var retainedSampleCount: Int { storage.count - head }

    public mutating func reset(keepingCapacity: Bool) {
        storage.removeAll(keepingCapacity: keepingCapacity)
        head = 0
        startIndex = 0
    }

    public mutating func append(_ samples: [Float]) {
        storage.append(contentsOf: samples)
    }

    public func samples(from requestedStart: Int, to requestedEnd: Int) -> [Float] {
        let lower = max(startIndex, min(requestedStart, endIndex))
        let upper = max(lower, min(requestedEnd, endIndex))
        guard upper > lower else { return [] }

        let lowerOffset = head + lower - startIndex
        let upperOffset = head + upper - startIndex
        return Array(storage[lowerOffset..<upperOffset])
    }

    public mutating func discard(before requestedIndex: Int) {
        let discardEnd = max(startIndex, min(requestedIndex, endIndex))
        let discardCount = discardEnd - startIndex
        guard discardCount > 0 else { return }

        head += discardCount
        startIndex = discardEnd

        if head >= 64_000, head * 2 >= storage.count {
            storage.removeFirst(head)
            head = 0
        }
    }
}

/// Shared transcript-boundary behavior for the macOS and iOS streaming paths.
public enum TranscriptSegments {
    /// Append a finalized segment, optionally removing the repeated words from
    /// the short audio overlap used at forced segment boundaries.
    public static func appending(
        _ segment: String,
        to existing: String,
        deduplicatingLeadingOverlap: Bool,
        maximumOverlapWords: Int = 12
    ) -> String {
        guard !segment.isEmpty else { return existing }
        guard !existing.isEmpty else { return segment }
        guard deduplicatingLeadingOverlap else {
            return joining(existing, segment)
        }

        let remainder = removingLeadingOverlap(
            from: segment,
            alreadyConfirmedIn: existing,
            maximumOverlapWords: maximumOverlapWords
        )
        guard !remainder.isEmpty else { return existing }
        return joining(existing, remainder)
    }

    /// Returns only text that was not already confirmed at an overlapping
    /// audio boundary. Meeting transcription uses this to keep timestamped
    /// segments separate while sharing the same multilingual merge behavior.
    public static func removingLeadingOverlap(
        from segment: String,
        alreadyConfirmedIn existing: String,
        maximumOverlapWords: Int = 12
    ) -> String {
        guard !segment.isEmpty, !existing.isEmpty else { return segment }

        if usesCompactBoundary(between: existing, and: segment) {
            return droppingCompactLeadingOverlap(
                from: segment,
                alreadyConfirmedIn: existing,
                maximumOverlapCharacters: max(0, maximumOverlapWords * 4)
            )
        }

        let existingWords = existing.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let segmentWords = segment.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let maximumOverlap = min(
            max(0, maximumOverlapWords),
            min(existingWords.count, segmentWords.count)
        )
        var overlap = 0

        if maximumOverlap > 0 {
            for count in stride(from: maximumOverlap, through: 1, by: -1) {
                let existingStart = existingWords.count - count
                let oldBoundary = existingWords[existingStart...].map(boundaryToken)
                let newBoundary = segmentWords.prefix(count).map(boundaryToken)
                if !oldBoundary.contains(""), oldBoundary == newBoundary {
                    overlap = count
                    break
                }
            }
        }

        let remainder = segmentWords.dropFirst(overlap)
        return remainder.joined(separator: " ")
    }

    public static func combining(confirmed: String, volatile: String) -> String {
        switch (confirmed.isEmpty, volatile.isEmpty) {
        case (true, true): return ""
        case (false, true): return confirmed
        case (true, false): return volatile
        case (false, false): return joining(confirmed, volatile)
        }
    }

    nonisolated public static func capitalizingFirstLetter(in text: String) -> String {
        guard let index = text.firstIndex(where: { $0.isLetter }) else { return text }
        var result = text
        result.replaceSubrange(index...index, with: text[index].uppercased())
        return result
    }

    private static func boundaryToken(_ word: String) -> String {
        String(
            word.lowercased().filter {
                $0.isLetter || $0.isNumber || $0 == "'"
            }
        )
    }

    /// Chinese, Japanese, and Thai do not use inter-word whitespace the way
    /// Latin-script dictation does. Determine spacing from the scripts nearest
    /// the segment boundary while ignoring punctuation and numbers.
    private static func usesCompactBoundary(
        between existing: String,
        and segment: String
    ) -> Bool {
        let trailingStyle = boundaryStyle(in: existing, fromEnd: true)
        let leadingStyle = boundaryStyle(in: segment, fromEnd: false)

        switch (trailingStyle, leadingStyle) {
        case (.compact?, .compact?): return true
        case (.compact?, nil), (nil, .compact?): return true
        default: return false
        }
    }

    private enum BoundaryStyle {
        case compact
        case spaced
    }

    private static func boundaryStyle(
        in text: String,
        fromEnd: Bool
    ) -> BoundaryStyle? {
        let characters: AnySequence<Character> = fromEnd
            ? AnySequence(text.reversed())
            : AnySequence(text)

        for character in characters where character.isLetter {
            return isCompactScript(character) ? .compact : .spaced
        }
        return nil
    }

    private static func isCompactScript(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x0E00...0x0E7F,       // Thai
                 0x3040...0x30FF,       // Hiragana and Katakana
                 0x31F0...0x31FF,       // Katakana phonetic extensions
                 0x3400...0x4DBF,       // CJK Extension A
                 0x4E00...0x9FFF,       // CJK unified ideographs
                 0xF900...0xFAFF,       // CJK compatibility ideographs
                 0xFF66...0xFF9D,       // Half-width Katakana
                 0x20000...0x2FA1F:     // Supplementary CJK ideographs
                return true
            default:
                return false
            }
        }
    }

    private struct CompactBoundaryUnit {
        let token: String
        let startIndex: String.Index
    }

    private static func droppingCompactLeadingOverlap(
        from segment: String,
        alreadyConfirmedIn existing: String,
        maximumOverlapCharacters: Int
    ) -> String {
        guard maximumOverlapCharacters > 0 else { return segment }

        let existingUnits = compactBoundaryUnits(in: existing)
        let segmentUnits = compactBoundaryUnits(in: segment)
        let maximumOverlap = min(
            maximumOverlapCharacters,
            min(existingUnits.count, segmentUnits.count)
        )
        guard maximumOverlap > 0 else { return segment }

        var overlap = 0
        for count in stride(from: maximumOverlap, through: 1, by: -1) {
            let existingStart = existingUnits.count - count
            let oldBoundary = existingUnits[existingStart...].map(\.token)
            let newBoundary = segmentUnits.prefix(count).map(\.token)
            if oldBoundary == newBoundary {
                overlap = count
                break
            }
        }
        guard overlap > 0 else { return segment }
        guard overlap < segmentUnits.count else { return "" }

        return String(segment[segmentUnits[overlap].startIndex...])
    }

    private static func compactBoundaryUnits(in text: String) -> [CompactBoundaryUnit] {
        text.indices.compactMap { index in
            let token = boundaryToken(String(text[index]))
            guard !token.isEmpty else { return nil }
            return CompactBoundaryUnit(token: token, startIndex: index)
        }
    }

    private static func joining(_ existing: String, _ segment: String) -> String {
        guard existing.last?.isWhitespace != true,
              segment.first?.isWhitespace != true,
              !beginsWithClosingPunctuation(segment),
              !usesCompactBoundary(between: existing, and: segment) else {
            return existing + segment
        }
        return existing + " " + segment
    }

    private static func beginsWithClosingPunctuation(_ text: String) -> Bool {
        guard let first = text.first else { return false }
        return ",.!?;:%)]}\u{00BB}\u{2019}\u{201D}\u{3001}\u{3002}\u{FF01}\u{FF09}\u{FF0C}\u{FF1A}\u{FF1B}\u{FF1F}\u{3009}\u{300B}\u{300D}\u{300F}\u{3011}".contains(first)
    }
}

/// A single lifecycle value replaces combinations of independent booleans
/// that can otherwise represent impossible recording states.
public enum RecordingLifecyclePhase: Equatable, Hashable, Sendable {
    case idle
    case starting(UInt)
    case recording(UInt)
    case stopping(UInt)
}

/// Pause at the audio callback, before either FIFO. Buffered audio from a
/// paused interval must not be transcribed after an immediate Resume.
nonisolated final class CaptureGate: @unchecked Sendable {
    private let lock = NSLock()
    private var paused = false

    var acceptsAudio: Bool {
        lock.withLock { !paused }
    }

    func setPaused(_ value: Bool) {
        lock.withLock { paused = value }
    }
}
