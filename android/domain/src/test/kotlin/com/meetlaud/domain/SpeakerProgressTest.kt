package com.meetlaud.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** Separating voices shows how far it is, as transcribing does (SP-9). The counterpart of TranscriptCleanupTests.swift. */
class SpeakerProgressTest {
    private val start = Instant.ofEpochSecond(1000)

    @Test
    fun transcribingAndSeparatingVoicesHaveAFractionWorthABar() {
        assertTrue(JobProgress(JobProgress.Phase.TRANSCRIBING, 0.3).isMeasurable)
        assertFalse(JobProgress(JobProgress.Phase.PREPARING, 0.0).isMeasurable)
        assertTrue(JobProgress(JobProgress.Phase.SEPARATING_SPEAKERS, 0.4).isMeasurable)
    }

    @Test
    fun separatingVoicesGivesTimeLeftOnceItCanBeMeasured() {
        val early = JobProgress(JobProgress.Phase.SEPARATING_SPEAKERS, 0.02, start, 0.0)
        assertNull(early.estimatedRemaining(start.plusSeconds(30)))
        val half = JobProgress(JobProgress.Phase.SEPARATING_SPEAKERS, 0.5, start, 0.0)
        assertEquals(60.0, half.estimatedRemaining(start.plusSeconds(60))!!, 0.001)
    }
}
