import Foundation

// MARK: - Background

extension SummaryCoordinator {
    /// Shows the running summary's progress where the system shows the lease, such as Android's notification. Only
    /// when the fraction moves: the live text changes many times a second.
    func reportToLease() {
        guard let lease, engine.runsInBackground, let running, let fraction = progress[running]?.fraction,
              fraction != leaseFraction
        else { return }
        leaseFraction = fraction
        Task { await lease.update(progress: fraction) }
    }
}
