@testable import Domain
import Foundation
import Testing

struct TranscribePlanTests {
    @Test func `a measured speed gives one number of minutes`() {
        let plan = TranscribePlan(duration: 3600, speed: .measured(10), rightNow: .great, isCharging: true)
        #expect(plan.minutes == 6 ... 6)
        #expect(!plan.deservesNote, "A short job on a device in good shape just starts")
    }

    @Test func `an estimated speed gives a range, shortest first`() {
        let plan = TranscribePlan(
            duration: 3600,
            speed: .estimated(low: 4, high: 8),
            rightNow: .great,
            isCharging: true,
        )
        #expect(plan.minutes == 8 ... 15)
        #expect(plan.deservesNote, "Fifteen minutes is long enough to mention")
    }

    @Test func `a device that is not at its best is always mentioned`() {
        let plan = TranscribePlan(
            duration: 60, speed: .measured(20), rightNow: .limited(.lowBattery), isCharging: false,
        )
        #expect(plan.deservesNote)
        #expect(plan.canWaitForCharger)
    }

    @Test func `an unknown speed has no time, and a charging device cannot wait for a charger`() {
        let plan = TranscribePlan(duration: 600, speed: .unknown, rightNow: .good(.warm), isCharging: true)
        #expect(plan.minutes == nil)
        #expect(!plan.canWaitForCharger)
    }

    @Test func `separating voices adds its own time`() {
        // An 18-minute meeting on a slow phone: the text at about real time, then the voices at 2.4 times.
        let plan = TranscribePlan(
            duration: 1087, speed: .measured(1.03), rightNow: .great, isCharging: true, voices: .measured(2.36),
        )
        #expect(plan.minutes == 26 ... 26, "18 minutes for the text alone left out the 8 that the voices take")
        let estimated = TranscribePlan(
            duration: 3600, speed: .estimated(low: 4, high: 8), rightNow: .great, isCharging: true,
            voices: .estimated(low: 2, high: 4),
        )
        #expect(estimated.minutes == 23 ... 45)
    }

    @Test func `even a tiny job takes at least a minute`() {
        let plan = TranscribePlan(duration: 5, speed: .measured(30), rightNow: .great, isCharging: true)
        #expect(plan.minutes == 1 ... 1)
    }
}
