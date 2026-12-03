import Foundation

/// Encodes a recording while it is still being recorded, so that Stop only has the last minute left (D-087).
///
/// Every few seconds it looks at the folder and encodes each segment that is closed: every segment but the newest,
/// which the capture writer still appends to. It never touches the segments, which stay the source of truth: if the
/// app ends, this work is lost and recovery encodes everything from them. A failure here only means `assemble` does
/// the whole job, as it did before.
final class AheadEncoder: @unchecked Sendable {
    // @unchecked: every mutable property is used only on `queue`.
    let directory: URL
    private let interval: DispatchTimeInterval
    private let queue = DispatchQueue(label: "meetlaud.encode-ahead", qos: .utility)
    private var timer: (any DispatchSourceTimer)?
    private var encoder: SegmentEncoder?
    private var hasFailed = false

    init(directory: URL, interval: DispatchTimeInterval) {
        self.directory = directory
        self.interval = interval
    }

    func start() {
        queue.async { [self] in
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(500))
            timer.setEventHandler { [weak self] in self?.encodeClosed() }
            timer.resume()
            self.timer = timer
        }
    }

    /// Encodes what is left and saves the file. Returns nil when the work done ahead cannot be used, so the caller
    /// encodes everything from the segments.
    func finish(into file: URL, progress: @escaping @Sendable (Double) -> Void) async -> TimeInterval? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                timer?.cancel()
                timer = nil
                continuation.resume(returning: finishOnQueue(into: file, progress: progress))
            }
        }
    }

    // MARK: - On the queue

    private func encodeClosed() {
        guard !hasFailed, let parts = try? SegmentEncoder.parts(in: directory), parts.count > 1 else { return }
        do {
            let encoder = try encoder ?? SegmentEncoder(directory: directory)
            self.encoder = encoder
            for part in parts[encoder.encodedParts ..< parts.count - 1] {
                try encoder.encode(part.url)
            }
        } catch {
            fail()
        }
    }

    private func finishOnQueue(into file: URL, progress: @escaping @Sendable (Double) -> Void) -> TimeInterval? {
        guard !hasFailed, let parts = try? SegmentEncoder.parts(in: directory) else {
            fail()
            return nil
        }
        do {
            let encoder = try encoder ?? SegmentEncoder(directory: directory)
            self.encoder = encoder
            guard encoder.encodedParts <= parts.count else { throw AssemblyError.noAudio }
            let total = parts.reduce(Int64(0)) { $0 + $1.bytes }
            let report = {
                if total > 0 {
                    progress(min(Double(encoder.encodedBytes) / Double(total), 1))
                }
            }
            report()
            for part in parts[encoder.encodedParts...] {
                try encoder.encode(part.url) { _ in report() }
            }
            let duration = try encoder.finish(into: file)
            self.encoder = nil
            return duration
        } catch {
            fail()
            return nil
        }
    }

    private func fail() {
        hasFailed = true
        encoder?.discard()
        encoder = nil
    }
}
