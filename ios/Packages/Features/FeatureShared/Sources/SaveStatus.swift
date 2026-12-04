import DesignSystem
import Domain
import Localization
import SwiftUI

/// Saving a recording's audio after Stop. On a slow phone, a long meeting takes minutes, and a screen with nothing
/// moving reads as a crash. So it shows what the transcription card shows: a bar that fills, the percentage, the time
/// that has passed, and the time left once it can be measured (D-079).
public struct SavingCard: View {
    private let progress: SaveProgress?

    /// Nil until the encoder has started, while the microphone is released.
    public init(progress: SaveProgress?) {
        self.progress = progress
    }

    private var fraction: Double? {
        guard let progress, !progress.hasFailed, progress.fraction > 0 else { return nil }
        return progress.fraction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.compact) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.Recorder.savingTitle)
                    .font(.dsHeading)
                    .foregroundStyle(Color.dsPrimaryText)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Spacing.small)
                if let fraction {
                    Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                        .font(.dsMeta.monospacedDigit())
                        .foregroundStyle(Color.dsPrimaryText)
                        .contentTransition(.numericText())
                }
            }

            ActivityBar(fraction: fraction)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                if let line = timing(at: context.date) {
                    Text(line)
                        .font(.dsNote.monospacedDigit())
                        .foregroundStyle(Color.dsSecondaryText)
                        .contentTransition(.numericText())
                }
            }

            Text(L10n.Recorder.savingNote)
                .font(.dsNote)
                .foregroundStyle(Color.dsSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .dsCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recorder.saving")
    }

    private func timing(at now: Date) -> String? {
        guard let progress, !progress.hasFailed else { return nil }
        let elapsed = L10n.Feedback.elapsed(TranscriptionStatusCard.format(now.timeIntervalSince(progress.startedAt)))
        guard let left = progress.estimatedRemaining(at: now) else { return elapsed }
        return [elapsed, L10n.Feedback.remaining(TranscriptionStatusCard.format(left))].joined(separator: " · ")
    }
}

public extension EnvironmentValues {
    /// Recordings whose audio is not saved yet, set once at the root, so every list shows them the same way.
    @Entry var recordingSaves: [RecordingID: SaveProgress] = [:]
}

public extension Recording {
    /// A recording opens once it is saved, and also while its audio is being saved or could not be saved yet, so the
    /// person can follow the save or keep the audio another way (SP-9). Never while it is being recorded.
    func canOpen(saves: [RecordingID: SaveProgress]) -> Bool {
        status == .ready || saves[id] != nil
    }
}

public extension SaveProgress {
    /// The state of the recording in a list, in place of its duration.
    var statusText: String {
        hasFailed ? L10n.Recorder.statusNotSaved : L10n.Recorder.statusFinishing
    }

    /// Working with the percentage while saving. Attention, not an error, when it failed: the audio is kept.
    @MainActor var badge: StatusBadge {
        if hasFailed {
            StatusBadge(L10n.Recorder.notSavedBadge, tone: .attention, symbol: "arrow.clockwise")
        } else {
            StatusBadge(
                L10n.Recorder.savingPercent(fraction.formatted(.percent.precision(.fractionLength(0)))),
                tone: .working,
                fraction: fraction,
            )
        }
    }
}
