import DesignSystem
import Domain
import FeatureShared
import SwiftUI

/// A recording whose audio is not saved yet: its save in progress, or what the person can do about a failed one
/// (SP-9). When another try saves it while this is open, `onSaved` shows the recording itself.
struct NotSavedPage: View {
    let recording: Recording
    let onSaved: () -> Void
    @Environment(\.recordingSaves) private var saves

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                Text(recording.title)
                    .font(.dsPageTitle)
                    .foregroundStyle(Color.dsPrimaryText)
                if let progress = saves[recording.id], !progress.hasFailed {
                    SavingCard(progress: progress)
                } else {
                    NotSavedCard(
                        recording: recording,
                        progress: saves[recording.id] ?? SaveProgress(startedAt: .now, hasFailed: true),
                    )
                }
            }
            .padding(Spacing.medium)
        }
        .onChange(of: saves[recording.id] == nil) { _, saved in
            if saved {
                onSaved()
            }
        }
    }
}
