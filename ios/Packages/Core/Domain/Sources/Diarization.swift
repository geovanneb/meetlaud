import Foundation

public protocol DiarizationEngine: ModelRunner {
    /// Reads the file by streaming, so that memory stays flat however long the meeting is. `progress` gets the
    /// fraction done, from 0 to 1, from any thread: on a slow phone, a long meeting takes many minutes (SP-9).
    func diarize(
        file: URL,
        speakers: SpeakerCount,
        progress: @escaping @Sendable (Double) -> Void,
    ) async throws -> [SpeakerTurn]
}

public extension DiarizationEngine {
    func diarize(file: URL, speakers: SpeakerCount = .automatic) async throws -> [SpeakerTurn] {
        try await diarize(file: file, speakers: speakers, progress: { _ in })
    }
}

public enum DiarizationProgress {
    /// Finding the voices, window by window, is most of the work. Grouping them is the rest.
    public static let findingShare = 0.9
}
