@testable import Domain
import Foundation
import Testing
import TestSupport

private struct Boom: Error {}

private final class TestClock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1000)
}

private struct Harness {
    let engine = FakeCaptureEngine()
    let store = InMemoryRecordingStore()
    let files = FakeRecordingFiles()
    let assembler = FakeAssembler()
    let activity = FakeActivityPresenter()
    let lease = FakeLease()
    let clock = TestClock()
    let coordinator: RecordingCoordinator

    init() {
        let clock = clock
        coordinator = RecordingCoordinator(
            engine: engine, store: store, files: files, assembler: assembler, activity: activity, lease: lease,
            now: { clock.date },
        )
    }

    /// Waits until the coordinator has processed what the fake engine sent.
    func settle(_ condition: @Sendable (RecordingSnapshot) -> Bool) async {
        for _ in 0 ..< 500 {
            if await condition(coordinator.currentSnapshot) {
                return
            }
            try? await Task.sleep(for: .milliseconds(2))
        }
        Issue.record("Condition was not reached")
    }
}

struct RecordingCoordinatorTests {
    @Test func `start saves to the database before capture and marks it as capturing`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        #expect(await harness.store.recording(id)?.status == .capturing)
        #expect(await harness.coordinator.currentSnapshot.status == .recording)
        #expect(await harness.activity.log == ["begin Sync"])
    }

    @Test func `encoding starts with the recording, so Stop has little left`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        #expect(try harness.assembler.encodingAhead == [harness.files.segmentsDirectory(for: id)])
    }

    @Test func `a failed start leaves nothing behind`() async throws {
        let harness = Harness()
        harness.engine.startError = Boom()
        await #expect(throws: Boom.self) { try await harness.coordinator.start(title: "Sync") }
        #expect(await harness.store.all.isEmpty)
        #expect(await harness.coordinator.currentSnapshot.status == .idle)
    }

    @Test func `a second start is rejected`() async throws {
        let harness = Harness()
        try await harness.coordinator.start(title: "A")
        await #expect(throws: RecordingError.alreadyRecording) {
            try await harness.coordinator.start(title: "B")
        }
    }

    @Test func `stop saves, cleans segments, and releases the session`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        let saved = try await harness.coordinator.stop()
        #expect(saved.status == .ready)
        #expect(saved.duration == 12)
        #expect(await harness.store.recording(id)?.status == .ready)
        #expect(!harness.files.hasSegments(for: id))
        #expect(harness.engine.calls == ["start", "stop", "deactivate"])
        #expect(await harness.coordinator.currentSnapshot.status == .idle)
    }

    @Test func `a failed save keeps the segments for recovery`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        harness.assembler.error = Boom()
        await #expect(throws: Boom.self) { try await harness.coordinator.stop() }
        #expect(await harness.store.recording(id)?.status == .capturing)
        #expect(harness.files.hasSegments(for: id))
    }

    @Test func `pause and resume record the gap`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        harness.engine.send(.progress(recorded: 10, level: 0.5))
        await harness.settle { $0.recorded == 10 }

        await harness.coordinator.pause()
        harness.clock.date.addTimeInterval(30)
        try await harness.coordinator.resume()

        let pauses = await harness.store.pauses(for: id)
        #expect(pauses == [PauseSpan(recordingID: id, position: 10, duration: 30, reason: .user)])
        #expect(await harness.coordinator.currentSnapshot.status == .recording)
    }

    @Test func `an interruption pauses and resumes by itself`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        harness.engine.send(.interruptionBegan)
        await harness.settle { $0.status == .paused(.interruption) }

        harness.clock.date.addTimeInterval(60)
        harness.engine.send(.interruptionEnded(shouldResume: true))
        await harness.settle { $0.status == .recording }

        #expect(await harness.store.pauses(for: id).first?.reason == .interruption)
    }

    @Test func `the app resumes even when the system does not suggest it`() async throws {
        let harness = Harness()
        try await harness.coordinator.start(title: "Sync")
        harness.engine.send(.interruptionBegan)
        await harness.settle { $0.status == .paused(.interruption) }
        harness.engine.send(.interruptionEnded(shouldResume: false))
        await harness.settle { $0.status == .recording }
    }

    @Test func `when resuming fails the user can resume manually`() async throws {
        let harness = Harness()
        try await harness.coordinator.start(title: "Sync")
        harness.engine.resumeError = Boom()
        harness.engine.send(.interruptionBegan)
        await harness.settle { $0.status == .paused(.interruption) }
        harness.engine.send(.interruptionEnded(shouldResume: true))
        await harness.settle { $0.needsManualResume }

        harness.engine.resumeError = nil
        try await harness.coordinator.resume()
        let snapshot = await harness.coordinator.currentSnapshot
        #expect(snapshot.status == .recording)
        #expect(!snapshot.needsManualResume)
    }

    @Test func `an interruption does not override a user pause`() async throws {
        let harness = Harness()
        try await harness.coordinator.start(title: "Sync")
        await harness.coordinator.pause()
        harness.engine.send(.interruptionBegan)
        harness.engine.send(.interruptionEnded(shouldResume: true))
        try await Task.sleep(for: .milliseconds(50))
        #expect(await harness.coordinator.currentSnapshot.status == .paused(.user))
    }

    @Test func `stopping during an interruption saves the recording`() async throws {
        let harness = Harness()
        try await harness.coordinator.start(title: "Sync")
        harness.engine.send(.interruptionBegan)
        await harness.settle { $0.status == .paused(.interruption) }
        let saved = try await harness.coordinator.stop()
        #expect(saved.status == .ready)
    }

    @Test func `an engine failure keeps the audio and asks the user`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        harness.engine.send(.failed("media services reset"))
        await harness.settle { $0.needsManualResume }
        #expect(await harness.store.recording(id)?.status == .capturing)
    }

    @Test func `markers use the audio position`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        harness.engine.send(.progress(recorded: 42, level: 0.1))
        await harness.settle { $0.recorded == 42 }
        try await harness.coordinator.addMarker(kind: .note, text: "Call legal")
        #expect(await harness.store.markers(for: id).first?.time == 42)
        #expect(await harness.coordinator.currentSnapshot.markers.count == 1)
    }

    @Test func `low storage warns`() async throws {
        let harness = Harness()
        try await harness.coordinator.start(title: "Sync")
        harness.files.available = 400_000_000
        harness.engine.send(.progress(recorded: 10, level: 0))
        await harness.settle(\.isStorageLow)
    }

    @Test func `critical storage stops and saves`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        harness.files.available = 50_000_000
        harness.engine.send(.progress(recorded: 10, level: 0))
        await harness.settle { $0.status == .idle }
        #expect(await harness.store.recording(id)?.status == .ready)
    }

    @Test func `recovery finishes a recording left by a crash`() async throws {
        let harness = Harness()
        let lost = Recording(title: "Lost", createdAt: .now, status: .capturing)
        await harness.store.insert(lost)
        harness.files.addSegments(for: lost.id)

        let recovered = try await harness.coordinator.recoverInterrupted()

        #expect(recovered.map(\.id) == [lost.id])
        let saved = await harness.store.recording(lost.id)
        #expect(saved?.status == .ready)
        #expect(saved?.wasRecovered == true)
        #expect(saved?.duration == 12)
    }

    @Test func `recovery removes a recording with no audio`() async throws {
        let harness = Harness()
        let empty = Recording(title: "Empty", createdAt: .now, status: .capturing)
        await harness.store.insert(empty)
        try await harness.coordinator.recoverInterrupted()
        #expect(await harness.store.recording(empty.id) == nil)
    }

    @Test func `recovery never touches the recording in progress`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Live")
        try await harness.coordinator.recoverInterrupted()
        #expect(await harness.store.recording(id)?.status == .capturing)
    }

    @Test func `failed recovery keeps the segments for a later try`() async throws {
        let harness = Harness()
        let lost = Recording(title: "Lost", createdAt: .now, status: .capturing)
        await harness.store.insert(lost)
        harness.files.addSegments(for: lost.id)
        harness.assembler.error = Boom()

        let recovered = try await harness.coordinator.recoverInterrupted()

        #expect(recovered.isEmpty)
        #expect(harness.files.hasSegments(for: lost.id))
        #expect(await harness.store.recording(lost.id)?.status == .capturing)
        #expect(await harness.coordinator.currentSaves[lost.id]?.hasFailed == true)
        #expect(await harness.lease.log == ["begin Lost", "end"])
    }

    // MARK: - Saving

    @Test func `saving shows its progress, and keeps the app running until the file is saved`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        harness.assembler.steps = [0.25, 0.5]
        let coordinator = harness.coordinator
        harness.assembler.whileSaving = {
            // Progress arrives from the encoder's thread, so it is in once the coordinator has handled it.
            for _ in 0 ..< 500 where await coordinator.currentSaves[id]?.fraction != 0.5 {
                try? await Task.sleep(for: .milliseconds(2))
            }
        }

        try await harness.coordinator.stop()

        #expect(await harness.coordinator.currentSaves.isEmpty)
        #expect(await harness.lease.log == ["begin Sync", "end"])
    }

    @Test func `while saving, the recording is listed as saving with its fraction`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        harness.assembler.steps = [0.4]
        let coordinator = harness.coordinator
        let seen = Seen()
        harness.assembler.whileSaving = {
            for _ in 0 ..< 500 where await coordinator.currentSaves[id]?.fraction != 0.4 {
                try? await Task.sleep(for: .milliseconds(2))
            }
            await seen.set(coordinator.currentSaves[id])
        }

        try await harness.coordinator.stop()

        let progress = try #require(await seen.value)
        #expect(progress.fraction == 0.4)
        #expect(!progress.hasFailed)
    }

    @Test func `a failed save is listed as not saved yet, and the lease ends`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        harness.assembler.error = Boom()
        await #expect(throws: Boom.self) { try await harness.coordinator.stop() }
        #expect(await harness.coordinator.currentSaves[id]?.hasFailed == true)
        #expect(await harness.lease.log == ["begin Sync", "end"])
    }

    @Test func `trying again saves what failed before`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        harness.assembler.error = Boom()
        await #expect(throws: Boom.self) { try await harness.coordinator.stop() }

        harness.assembler.error = nil
        let recovered = try await harness.coordinator.recoverInterrupted()

        #expect(recovered.map(\.id) == [id])
        #expect(await harness.store.recording(id)?.status == .ready)
        #expect(await harness.coordinator.currentSaves.isEmpty)
    }

    @Test func `time left appears only once it can be measured`() {
        let start = Date(timeIntervalSince1970: 0)
        #expect(SaveProgress(fraction: 0.5, startedAt: start)
            .estimatedRemaining(at: start.addingTimeInterval(4)) == nil)
        #expect(SaveProgress(fraction: 0.01, startedAt: start)
            .estimatedRemaining(at: start.addingTimeInterval(60)) == nil)
        #expect(SaveProgress(fraction: 0.25, startedAt: start)
            .estimatedRemaining(at: start.addingTimeInterval(60)) == 180)
        let failed = SaveProgress(fraction: 0.5, startedAt: start, hasFailed: true)
        #expect(failed.estimatedRemaining(at: start.addingTimeInterval(60)) == nil)
    }
}

/// The way out when saving keeps failing (SP-9).
struct RecordingWAVTests {
    @Test func `after the second failure the audio can be kept as a WAV`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        harness.assembler.error = Boom()
        await #expect(throws: Boom.self) { try await harness.coordinator.stop() }
        #expect(await harness.coordinator.currentSaves[id]?.canSaveAsWAV == false)

        _ = try await harness.coordinator.recoverInterrupted()
        let saves = await harness.coordinator.currentSaves
        #expect(saves[id]?.failures == 2)
        #expect(saves[id]?.canSaveAsWAV == true)

        let file = URL(filePath: "/tmp/Sync.wav")
        try await harness.coordinator.saveAsWAV(id, to: file)
        #expect(harness.assembler.wavFiles == [file])
        // Still waiting to be saved, with all of its audio.
        #expect(harness.files.hasSegments(for: id))
        #expect(await harness.store.recording(id)?.status == .capturing)
    }

    @Test func `a recording still being recorded is never written as a WAV`() async throws {
        let harness = Harness()
        let id = try await harness.coordinator.start(title: "Sync")
        await #expect(throws: RecordingError.self) {
            try await harness.coordinator.saveAsWAV(id, to: URL(filePath: "/tmp/Sync.wav"))
        }
    }
}

private actor Seen {
    var value: SaveProgress?

    func set(_ value: SaveProgress?) {
        self.value = value
    }
}
