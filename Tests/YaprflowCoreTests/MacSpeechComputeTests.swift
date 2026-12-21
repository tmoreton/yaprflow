#if os(macOS)
import CoreML
import Foundation
import Testing
@testable import YaprflowCore

@Suite("Mac speech model preparation")
struct MacSpeechComputeTests {
    private enum Failure: Error { case accelerator, cpu }

    private func withPolicy(
        _ test: (MacSpeechComputePolicy) async throws -> Void
    ) async throws {
        let suite = "YaprflowTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try await test(MacSpeechComputePolicy(defaults: defaults, runtime: "first"))
    }

    @Test("Unavailable hardware uses CPU without disabling future acceleration")
    func unavailable() async throws {
        try await withPolicy { policy in
            let first = try await policy.prepare(hasNeuralEngine: false) { $0 }
            #expect(first == .cpuOnly)
            for _ in 0..<3 {
                let next = try await policy.prepare(hasNeuralEngine: true) { $0 }
                #expect(next == .cpuAndNeuralEngine)
            }
        }
    }

    @Test("Preparation failure retries once on CPU and persists until an app or OS update")
    func fallback() async throws {
        try await withPolicy { policy in
            var attempts: [MLComputeUnits] = []
            let result = try await policy.prepare(hasNeuralEngine: true) { units in
                attempts.append(units)
                if units == .cpuAndNeuralEngine { throw Failure.accelerator }
                return units
            }
            #expect(attempts == [.cpuAndNeuralEngine, .cpuOnly])
            #expect(result == .cpuOnly)
            let again = try await policy.prepare(hasNeuralEngine: true) { $0 }
            #expect(again == .cpuOnly)
            let upgraded = MacSpeechComputePolicy(defaults: policy.defaults, runtime: "second")
            let next = try await upgraded.prepare(hasNeuralEngine: true) { $0 }
            #expect(next == .cpuAndNeuralEngine)
        }
    }

    @Test("CPU errors are reported without retrying indefinitely")
    func bothFail() async throws {
        try await withPolicy { policy in
            var attempts: [MLComputeUnits] = []
            do {
                try await policy.prepare(hasNeuralEngine: true) { units in
                    attempts.append(units)
                    throw units == .cpuOnly ? Failure.cpu : Failure.accelerator
                }
                Issue.record("Failed model preparation was ignored")
            } catch Failure.cpu {}
            #expect(attempts == [.cpuAndNeuralEngine, .cpuOnly])
        }
    }

    @Test("The crash guard is active during native preparation and cleared on cancellation")
    func interruption() async throws {
        try await withPolicy { policy in
            var attempts: [MLComputeUnits] = []
            do {
                try await policy.prepare(hasNeuralEngine: true) { units in
                    attempts.append(units)
                    let restarted = MacSpeechComputePolicy(defaults: policy.defaults, runtime: "first")
                    let backend = try await restarted.prepare(hasNeuralEngine: true) { $0 }
                    #expect(backend == .cpuOnly)
                    throw CancellationError()
                }
                Issue.record("Cancellation was ignored")
            } catch is CancellationError {}
            #expect(attempts == [.cpuAndNeuralEngine])
            let next = try await policy.prepare(hasNeuralEngine: true) { $0 }
            #expect(next == .cpuAndNeuralEngine)
        }
    }

    @Test("Only consecutive slow compilations disable the Neural Engine")
    func repeatedCompilation() async throws {
        try await withPolicy { policy in
            policy.recordSuccess(elapsed: .seconds(13))
            let cached = try await policy.prepare(hasNeuralEngine: true) { $0 }
            #expect(cached == .cpuAndNeuralEngine)
            policy.recordSuccess(elapsed: .seconds(13))
            policy.recordSuccess(elapsed: .seconds(10))
            let next = try await policy.prepare(hasNeuralEngine: true) { $0 }
            #expect(next == .cpuOnly)
        }
    }
}
#endif
