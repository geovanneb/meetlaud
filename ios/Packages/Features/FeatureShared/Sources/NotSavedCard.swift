import DesignSystem
import Domain
import Localization
import SwiftUI

/// What a screen can do about a recording whose audio is not saved yet. Set once at the root, as `recordingSaves`.
public struct RecordingSaveActions: Sendable {
    public var retry: @MainActor @Sendable () -> Void
    public var saveAsWAV: @MainActor @Sendable (RecordingID, URL) async throws -> Void

    public init(
        retry: @escaping @MainActor @Sendable () -> Void,
        saveAsWAV: @escaping @MainActor @Sendable (RecordingID, URL) async throws -> Void,
    ) {
        self.retry = retry
        self.saveAsWAV = saveAsWAV
    }

    public static let none = RecordingSaveActions(retry: {}, saveAsWAV: { _, _ in })
}

public extension EnvironmentValues {
    @Entry var recordingSaveActions = RecordingSaveActions.none
}

/// A recording whose save failed, opened from a list. It says that the audio is safe, and offers to try again. After
/// more than one failure, it also offers a WAV file: the same audio with no codec, which the person can share or keep,
/// so a meeting is never out of reach because one phone's encoder fails (SP-9).
public struct NotSavedCard: View {
    private let recording: Recording
    private let progress: SaveProgress
    @Environment(\.recordingSaveActions) private var actions
    @State private var wavFile: URL?
    @State private var isWriting = false
    @State private var wavFailed = false

    public init(recording: Recording, progress: SaveProgress) {
        self.recording = recording
        self.progress = progress
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.compact) {
            Text(L10n.Recorder.notSavedTitle)
                .font(.dsHeading)
                .foregroundStyle(Color.dsPrimaryText)
                .accessibilityAddTraits(.isHeader)
            Text(L10n.Recorder.notSavedNote)
                .font(.dsNote)
                .foregroundStyle(Color.dsSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button(L10n.Recorder.retrySave, systemImage: "arrow.clockwise") { actions.retry() }
                .secondaryAction()
                .accessibilityIdentifier("notSaved.retry")
            if progress.canSaveAsWAV {
                wav
            }
        }
        .dsCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recording.notSaved")
    }

    @ViewBuilder private var wav: some View {
        Text(L10n.Recorder.saveWAVNote)
            .font(.dsNote)
            .foregroundStyle(Color.dsSecondaryText)
            .fixedSize(horizontal: false, vertical: true)
        if let wavFile {
            ShareLink(item: wavFile) {
                Label(L10n.Recorder.shareWAV, systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .primaryAction()
            .accessibilityIdentifier("notSaved.shareWAV")
        } else {
            Button {
                Task { await writeWAV() }
            } label: {
                if isWriting {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    Label(L10n.Recorder.saveWAV, systemImage: "waveform")
                        .frame(maxWidth: .infinity)
                }
            }
            .primaryAction()
            .disabled(isWriting)
            .accessibilityIdentifier("notSaved.saveWAV")
            if wavFailed {
                Text(L10n.Recorder.saveWAVFailed)
                    .font(.dsNote)
                    .foregroundStyle(Color.dsSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func writeWAV() async {
        isWriting = true
        wavFailed = false
        defer { isWriting = false }
        let file = FileManager.default.temporaryDirectory
            .appending(path: "wav-\(recording.id.rawValue.uuidString)")
            .appending(path: "\(Self.fileName(for: recording.title)).wav")
        do {
            try await actions.saveAsWAV(recording.id, file)
            wavFile = file
        } catch {
            wavFailed = true
        }
    }

    /// The title as a file name: no characters a file system or a share target would refuse.
    static func fileName(for title: String) -> String {
        let cleaned = title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t"))
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "Meetlaud" : String(cleaned.prefix(80))
    }
}
