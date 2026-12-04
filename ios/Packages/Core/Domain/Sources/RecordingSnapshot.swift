import Foundation

public enum CaptureStatus: Hashable, Sendable {
    case idle
    case recording
    case paused(PauseReason)
    /// Encoding the final file. The audio is already safe on disk.
    case finishing

    public var isActive: Bool {
        self != .idle
    }
}

/// Everything the interface needs to draw the recording in progress.
public struct RecordingSnapshot: Hashable, Sendable {
    public var status: CaptureStatus = .idle
    public var recordingID: RecordingID?
    public var title = ""
    public var recorded: TimeInterval = 0
    /// Audio level from 0 to 1.
    public var level: Float = 0
    public var markers: [Marker] = []
    public var isStorageLow = false
    /// The system ended the interruption but would not let capture resume on its own.
    public var needsManualResume = false

    public init() {}
}

/// A recording whose audio is not saved yet: being encoded after Stop or after a crash, or waiting for another try.
/// On a slow phone, saving a long meeting takes minutes, and it must never look stuck.
public struct SaveProgress: Hashable, Sendable {
    /// From 0 to 1.
    public var fraction: Double
    public var startedAt: Date
    /// The last try failed. The segments are kept, and the next try starts over.
    public var hasFailed: Bool
    /// Tries that failed since the app started.
    public var failures: Int

    /// After this many failed tries, the person can keep the audio as a WAV file instead (SP-9).
    public static let failuresBeforeWAV = 2

    public init(fraction: Double = 0, startedAt: Date, hasFailed: Bool = false, failures: Int = 0) {
        self.fraction = fraction
        self.startedAt = startedAt
        self.hasFailed = hasFailed
        self.failures = failures
    }

    /// Saving failed more than once, so trying again alone may never work. The audio is still all there.
    public var canSaveAsWAV: Bool {
        hasFailed && failures >= Self.failuresBeforeWAV
    }

    /// Time left, from the speed of this try so far. The same rule as `JobProgress`: nothing until it can be measured.
    public func estimatedRemaining(at now: Date) -> TimeInterval? {
        let elapsed = now.timeIntervalSince(startedAt)
        guard !hasFailed, fraction >= 0.05, elapsed >= 5, fraction < 1 else { return nil }
        return elapsed / fraction * (1 - fraction)
    }
}

public struct AudioInput: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public enum CaptureEvent: Sendable {
    case progress(recorded: TimeInterval, level: Float)
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool)
    case failed(String)
}

public enum MicrophoneAccess: Sendable {
    case undetermined, granted, denied
}
