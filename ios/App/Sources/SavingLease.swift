import Domain
import Localization
import UIKit

/// Keeps the app running while a recording's audio is saved. Until Stop, the microphone kept the app running. After
/// it, a person who locks the phone at the end of a meeting would leave the save frozen until they came back.
///
/// Two requests, since either can be refused. Background time covers a Stop from the Lock Screen, where a continued
/// processing task cannot start. The continued processing task covers a long save on a slow iPhone, past the few
/// seconds of background time, and shows its progress in the system. Neither is needed: a save that iOS stops starts
/// over from the segments, at the next launch or when the app comes back.
@MainActor
final class SavingLease: BackgroundWorkLease {
    private let continued = ContinuedProcessingLease(kind: "save", subtitle: L10n.Recorder.statusFinishing)
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    func begin(title: String) async {
        if backgroundTask == .invalid {
            // iOS calls this on the main thread, and the time must be given back before it returns.
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "save") { [weak self] in
                MainActor.assumeIsolated {
                    self?.endBackgroundTask()
                }
            }
        }
        await continued.begin(title: title)
    }

    func update(progress: Double) async {
        await continued.update(progress: progress)
    }

    func end() async {
        await continued.end()
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
