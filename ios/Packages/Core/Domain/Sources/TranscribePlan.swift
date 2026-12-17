import Foundation

/// What a person should know before a long transcription starts: how long it should take, and whether the device is
/// in a good state for it.
public struct TranscribePlan: Equatable, Sendable {
    /// Expected minutes, as a range when the speed is only estimated. Nil when nothing is known about the speed.
    public let minutes: ClosedRange<Int>?
    public let rightNow: RightNow
    public let isCharging: Bool

    /// A job this long is worth a word first, even when the device is fine.
    public static let longJobMinutes = 10

    /// `voices` is the speed of separating voices, which runs over the whole meeting after the text. Unknown when
    /// there is no voice model, or it never ran here: the time is then the text's alone.
    public init(
        duration: TimeInterval,
        speed: SpeedEvidence,
        rightNow: RightNow,
        isCharging: Bool,
        voices: SpeedEvidence = .unknown,
    ) {
        self.rightNow = rightNow
        self.isCharging = isCharging
        // The faster speeds give the shorter time.
        if let fast = Self.seconds(duration, speed, voices, fastest: true),
           let slow = Self.seconds(duration, speed, voices, fastest: false)
        {
            minutes = Self.minutes(fast) ... max(Self.minutes(fast), Self.minutes(slow))
        } else {
            minutes = nil
        }
    }

    /// Short jobs on a device in good shape just start.
    public var deservesNote: Bool {
        rightNow != .great || (minutes?.upperBound ?? 0) >= Self.longJobMinutes
    }

    /// Waiting for a charger only helps when there is no charger yet.
    public var canWaitForCharger: Bool {
        !isCharging
    }

    private static func seconds(
        _ duration: TimeInterval, _ speed: SpeedEvidence, _ voices: SpeedEvidence, fastest: Bool,
    ) -> Double? {
        guard duration > 0, let text = bound(speed, fastest: fastest), text > 0 else { return nil }
        let voice = bound(voices, fastest: fastest).flatMap { $0 > 0 ? duration / $0 : nil } ?? 0
        return duration / text + voice
    }

    private static func bound(_ speed: SpeedEvidence, fastest: Bool) -> Double? {
        switch speed {
        case let .measured(value): value
        case let .estimated(low, high): fastest ? high : low
        case .unknown: nil
        }
    }

    private static func minutes(_ seconds: Double) -> Int {
        max(1, Int((seconds / 60).rounded(.up)))
    }
}
