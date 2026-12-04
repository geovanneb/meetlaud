import Foundation

// MARK: - Speakers again

public extension TranscriptionCoordinator {
    /// Whether voices can be separated at all: a speaker model is installed.
    func canSeparateSpeakers() async -> Bool {
        await speakers?.isAvailable() ?? false
    }

    /// Separates voices again on a finished transcript, for example with the number of people the person knows
    /// spoke. The text stays as it is. Names come back as suggestions from saved voices, since the old speakers no
    /// longer line up with the new ones.
    func redetectSpeakers(_ id: RecordingID, count: SpeakerCount) async throws {
        guard let speakers, await speakers.isAvailable() else { return }
        // A transcription still running for this meeting will separate voices itself.
        guard try await store.job(for: id) == nil else { return }
        // Waits for any other heavy model, so that two are never loaded at once.
        await arbiter.acquire()
        includesSpeakers = true
        report(id, .separatingSpeakers, 0)
        do {
            try await speakers.run(
                id: id, file: files.audioFile(for: id), speakers: count, progress: speakersProgress(id),
            )
        } catch {
            progress[id] = nil
            await arbiter.release()
            throw error
        }
        progress[id] = nil
        await arbiter.release()
    }
}

extension TranscriptionCoordinator {
    /// Separating voices on a slow phone takes many minutes for a long meeting, so it shows how far it is (SP-9).
    /// The engine reports from its own thread, and only steps worth drawing reach the screens.
    func speakersProgress(_ id: RecordingID) -> @Sendable (Double) -> Void {
        { [weak self] fraction in
            Task { await self?.reportSpeakers(id, fraction) }
        }
    }

    private func reportSpeakers(_ id: RecordingID, _ fraction: Double) {
        guard let current = progress[id], current.phase == .separatingSpeakers,
              fraction >= current.fraction + 0.005 || (fraction >= 1 && current.fraction < 1)
        else { return }
        report(id, .separatingSpeakers, min(fraction, 1))
    }
}
