import Foundation

/// Saving a recording's audio after Stop, and a recording that is not saved yet.
public extension L10n.Recorder {
    static var statusNotSaved: String { L10n.text("recorder.status.not_saved") }
    static var savingTitle: String { L10n.text("recorder.saving_title") }
    static var savingNote: String { L10n.text("recorder.saving_note") }
    static var notSavedBadge: String { L10n.text("recorder.not_saved_badge") }
    static var notSavedTitle: String { L10n.text("recorder.not_saved_title") }
    static var notSavedNote: String { L10n.text("recorder.not_saved_note") }
    static var retrySave: String { L10n.text("recorder.retry_save") }
    static var saveWAV: String { L10n.text("recorder.save_wav") }
    static var saveWAVNote: String { L10n.text("recorder.save_wav_note") }
    static var saveWAVFailed: String { L10n.text("recorder.save_wav_failed") }
    static var shareWAV: String { L10n.text("recorder.share_wav") }

    static func savingPercent(_ percent: String) -> String {
        String(format: L10n.text("recorder.saving_percent"), percent)
    }
}
