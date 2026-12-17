@testable import Domain
import Foundation
import Testing
import TestSupport

// Unchecked: the test writes the date only from the fake diarizer's hook, while the coordinator waits for it, so the
// coordinator never reads it at the same moment.
private final class TestClock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_000_000)
}

/// The recorded speed picks the speech model for the next meeting (RecommendationEngine), so it must time only that
/// model. Separating voices runs another one, whose own time the estimate before a transcription adds.
struct TranscriptionSpeedTests {
    @Test func `the recorded speed leaves out separating voices`() async throws {
        let store = FakeTranscriptStore()
        let clock = TestClock()
        let diarizer = FakeDiarizationEngine(turns: [
            SpeakerTurn(speaker: "A", start: 0, end: 500, embedding: [1, 0]),
        ])
        // Separating voices takes a long time on a slow phone: here, 1,000 seconds go by while it runs.
        await diarizer.setSteps([0.5]) { clock.date.addTimeInterval(1000) }
        let model = ModelDescriptor(
            id: "m", displayName: "M", roles: [.transcription], runtime: .whisperKit, languages: ["en"],
        )
        let voices = ModelDescriptor(
            id: "v", displayName: "V", roles: [.speakerSeparation], runtime: .fluidAudio, languages: [],
        )
        let engine = FakeTranscriptionEngine()
        let pipeline = SpeakerPipeline(
            store: FakeSpeakerStore(), transcripts: store, engine: diarizer, model: { (voices, nil) },
        )
        let coordinator = TranscriptionCoordinator(
            store: store, usage: store, recordings: InMemoryRecordingStore(), files: FakeRecordingFiles(),
            source: FakeWindowSource(duration: 500), device: FakeDeviceMonitor(), lease: FakeLease(),
            arbiter: ModelArbiter(), speakers: pipeline,
            models: { $0 == "m" ? (model, nil) : nil },
            engines: { _ in engine },
            now: { clock.date },
        )
        let id = RecordingID()
        try await coordinator.enqueue(id, modelID: "m", language: "en")
        for _ in 0 ..< 500 where await !store.jobs().isEmpty {
            try await Task.sleep(for: .milliseconds(2))
        }
        for _ in 0 ..< 100 where await store.allStats.count < 2 {
            try await Task.sleep(for: .milliseconds(2))
        }
        let stats = await store.allStats
        let speech = try #require(stats.first { $0.modelID == "m" })
        #expect(speech.audioDuration == 500)
        #expect(speech.wallTime < 1000, "The 1,000 seconds spent separating voices are not the speech model's")
        let separation = try #require(stats.first { $0.modelID == "v" })
        #expect(separation.wallTime >= 1000, "Separating voices has its own speed")
    }
}
