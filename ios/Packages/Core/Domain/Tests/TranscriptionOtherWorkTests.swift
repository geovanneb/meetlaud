@testable import Domain
import Foundation
import Testing
import TestSupport

private actor Flag {
    var isSet = false
    func set() {
        isSet = true
    }
}

/// A transcription the person asked for comes before background work that holds the heavy model in turns, as the
/// search index does: that work pauses for it and goes on after.
struct TranscriptionOtherWorkTests {
    @Test func `background work holding the model pauses for a transcription, and goes on after`() async throws {
        let store = FakeTranscriptStore()
        let arbiter = ModelArbiter()
        // The search index is in the middle of a meeting, and holds the model.
        await arbiter.acquire()
        let resumed = Flag()
        let model = ModelDescriptor(
            id: "m", displayName: "M", roles: [.transcription], runtime: .whisperKit, languages: ["en"],
        )
        let engine = FakeTranscriptionEngine()
        let coordinator = TranscriptionCoordinator(
            store: store, usage: store, recordings: InMemoryRecordingStore(), files: FakeRecordingFiles(),
            source: FakeWindowSource(duration: 30), device: FakeDeviceMonitor(), lease: FakeLease(),
            arbiter: arbiter,
            models: { $0 == "m" ? (model, nil) : nil },
            engines: { _ in engine },
            pauseOtherWork: { await arbiter.release() },
            resumeOtherWork: { await resumed.set() },
        )
        try await coordinator.enqueue(RecordingID(), modelID: "m", language: "en")
        for _ in 0 ..< 500 {
            if await store.jobs().isEmpty, await resumed.isSet { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(await store.jobs().isEmpty, "The transcription did not wait behind the other work")
        #expect(await resumed.isSet)
    }
}
