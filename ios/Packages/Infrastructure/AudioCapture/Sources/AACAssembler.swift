import Domain
import Foundation

public enum AssemblyError: Error {
    case noAudio
}

/// Encodes raw segments into the final M4A. Never deletes the segments: the caller does, once the file is saved.
///
/// While a meeting is recorded, it encodes each closed segment ahead of time, so Stop has only the last minute left
/// (D-087). When that work is missing, after a crash, or failed, it encodes the whole recording from the segments.
/// Reports progress by bytes, since the size of every segment is known before encoding starts.
public actor AACAssembler: AudioAssembler {
    private var ahead: [URL: AheadEncoder] = [:]
    private let interval: DispatchTimeInterval

    /// - Parameter interval: How often to look for closed segments while recording. A segment closes every minute.
    public init(interval: DispatchTimeInterval = .seconds(10)) {
        self.interval = interval
    }

    public func encodeAhead(segments directory: URL, into _: URL) async {
        let key = directory.standardizedFileURL
        guard ahead[key] == nil else { return }
        let encoder = AheadEncoder(directory: directory, interval: interval)
        ahead[key] = encoder
        encoder.start()
    }

    public func assemble(
        segments directory: URL,
        into file: URL,
        progress: @escaping @Sendable (Double) -> Void,
    ) async throws -> TimeInterval {
        let session = ahead.removeValue(forKey: directory.standardizedFileURL)
        if let session, let duration = await session.finish(into: file, progress: progress) {
            return duration
        }
        return try await Task.detached(priority: .userInitiated) {
            try Self.encode(segments: directory, into: file, progress: progress)
        }.value
    }

    public func writeWAV(
        segments directory: URL,
        to file: URL,
        progress: @escaping @Sendable (Double) -> Void,
    ) async throws {
        try await Task.detached(priority: .userInitiated) {
            try WAVWriter.write(segments: directory, to: file, progress: progress)
        }.value
    }

    private static func encode(
        segments directory: URL,
        into file: URL,
        progress: @Sendable (Double) -> Void,
    ) throws -> TimeInterval {
        let parts = try SegmentEncoder.parts(in: directory)
        let total = parts.reduce(Int64(0)) { $0 + $1.bytes }
        let encoder = try SegmentEncoder(directory: directory)
        do {
            for part in parts {
                try encoder.encode(part.url) { _ in
                    if total > 0 {
                        progress(min(Double(encoder.encodedBytes) / Double(total), 1))
                    }
                }
            }
            return try encoder.finish(into: file)
        } catch {
            encoder.discard()
            throw error
        }
    }
}
