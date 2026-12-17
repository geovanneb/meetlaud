package com.meetlaud.domain

import org.junit.Assert.assertEquals
import org.junit.Test

/** As TranscribePlanTests.swift: the time before a transcription counts separating voices too. */
class TranscribePlanVoicesTest {
    @Test
    fun separatingVoicesAddsItsOwnTime() {
        // An 18-minute meeting on a slow phone: the text at about real time, then the voices at 2.4 times.
        val plan = TranscribePlan(1087.0, SpeedEvidence.Measured(1.03), RightNow.Great, true, SpeedEvidence.Measured(2.36))
        assertEquals("18 minutes for the text alone left out the 8 that the voices take", 26..26, plan.minutes)
        val estimated = TranscribePlan(3600.0, SpeedEvidence.Estimated(4.0, 8.0), RightNow.Great, true, SpeedEvidence.Estimated(2.0, 4.0))
        assertEquals(23..45, estimated.minutes)
    }

    @Test
    fun withoutVoicesTheTimeIsTheTextsAlone() {
        val plan = TranscribePlan(3600.0, SpeedEvidence.Estimated(4.0, 8.0), RightNow.Great, true)
        assertEquals(8..15, plan.minutes)
    }
}
