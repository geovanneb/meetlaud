import Foundation

// MARK: - Saving and recovery

/// Saving a recording's audio, after Stop and after a crash. On a slow phone, saving a long meeting takes minutes, so
/// every save reports its progress, holds the background lease, and leaves the recording marked when it fails, so a
/// later try can finish it.
public extension RecordingCoordinator {
    /// Finishes recordings that a crash or a failed save left behind. Returns the ones it saved. Safe to call again
    /// at any time, such as when the app comes back: a call while another runs returns nothing.
    @discardableResult
    func recoverInterrupted() async throws -> [Recording] {
        guard !isRecovering else { return [] }
        isRecovering = true
        defer { isRecovering = false }
        var recovered: [Recording] = []
        let waiting = try await store.recordings(status: .capturing).filter { $0.id != current?.id }
        // Each one shows as not saved yet until its turn, not only the one being saved.
        for recording in waiting where files.hasSegments(for: recording.id) && saving[recording.id] == nil {
            saving[recording.id] = SaveProgress(startedAt: now(), hasFailed: true)
        }
        for var recording in waiting {
            guard files.hasSegments(for: recording.id) else {
                try await store.delete(recording.id)
                try? files.removeAll(for: recording.id)
                saving[recording.id] = nil
                continue
            }
            await holdLease(title: recording.title)
            do {
                try await save(&recording)
            } catch {
                // Keep the segments. A later try, or a future version, can save them.
                markFailed(recording.id)
                await releaseLease()
                continue
            }
            await releaseLease()
            recording.status = .ready
            recording.wasRecovered = true
            try await store.update(recording)
            try? files.removeSegments(for: recording.id)
            saving[recording.id] = nil
            recovered.append(recording)
        }
        return recovered
    }

    /// Writes the recording's audio as a WAV file the person can keep and share, after saving failed more than once.
    /// The recording stays as it is, with its segments, so a later version or a later try can still save it.
    func saveAsWAV(_ id: RecordingID, to file: URL) async throws {
        guard id != current?.id, files.hasSegments(for: id) else { throw RecordingError.noActiveRecording }
        try await assembler.writeWAV(segments: files.segmentsDirectory(for: id), to: file, progress: { _ in })
    }
}

extension RecordingCoordinator {
    /// Encodes the segments into the final file, with progress for the screens and the system.
    func save(_ recording: inout Recording) async throws {
        let id = recording.id
        saving[id] = SaveProgress(startedAt: now(), failures: saving[id]?.failures ?? 0)
        recording.duration = try await assembler.assemble(
            segments: files.segmentsDirectory(for: recording.id),
            into: files.audioFile(for: recording.id),
            progress: { [weak self] fraction in
                Task { await self?.report(fraction, for: id) }
            },
        )
    }

    /// Progress only moves forward, and only in steps worth drawing.
    func report(_ fraction: Double, for id: RecordingID) async {
        guard var progress = saving[id], !progress.hasFailed, fraction >= progress.fraction + Limits.saveStep
            || (fraction >= 1 && progress.fraction < 1)
        else { return }
        progress.fraction = fraction
        saving[id] = progress
        await lease.update(progress: fraction)
    }

    func markFailed(_ id: RecordingID) {
        var progress = saving[id] ?? SaveProgress(startedAt: now())
        progress.hasFailed = true
        progress.failures += 1
        saving[id] = progress
    }

    func holdLease(title: String) async {
        leaseHolders += 1
        if leaseHolders == 1 {
            await lease.begin(title: title)
        }
    }

    func releaseLease() async {
        leaseHolders = max(0, leaseHolders - 1)
        if leaseHolders == 0 {
            await lease.end()
        }
    }
}
