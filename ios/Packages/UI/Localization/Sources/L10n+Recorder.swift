import Foundation

/// Saving a recording's audio after Stop, and a recording that is not saved yet.
public extension L10n.Recorder {
    static var statusNotSaved: String { L10n.text("recorder.status.not_saved") }
    static var savingTitle: String { L10n.text("recorder.saving_title") }
    static var savingNote: String { L10n.text("recorder.saving_note") }
    static var notSavedBadge: String { L10n.text("recorder.not_saved_badge") }

    static func savingPercent(_ percent: String) -> String {
        String(format: L10n.text("recorder.saving_percent"), percent)
    }
}
