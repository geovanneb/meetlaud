package com.meetlaud.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant

/** A long summary on a slow phone shows how long it has run, and how long is left (SP-9). As SummaryTests.swift. */
class SummaryProgressTimingTest {
    private val start = Instant.ofEpochSecond(1000)

    @Test
    fun aPhaseKeepsItsStartAndTheSummaryKeepsItsOwn() {
        val reading = SummaryProgress(SummaryProgress.Phase.READING, 0.0).continuing(null, start)
        val later = SummaryProgress(SummaryProgress.Phase.READING, 0.5).continuing(reading, start.plusSeconds(60))
        assertEquals(start, later.phaseStartedAt)
        val writing = SummaryProgress(SummaryProgress.Phase.WRITING, 0.0).continuing(later, start.plusSeconds(120))
        assertEquals(start, writing.startedAt)
        assertEquals(start.plusSeconds(120), writing.phaseStartedAt)
    }

    @Test
    fun waitingIsNotTimed() {
        val waiting = SummaryProgress(SummaryProgress.Phase.WAITING, 0.4).continuing(null, start)
        assertNull(waiting.startedAt)
        assertNull(waiting.estimatedRemaining(start.plusSeconds(60)))
    }

    @Test
    fun timeLeftComesFromTheWritingSpeedOnceItCanBeMeasured() {
        val first = SummaryProgress(SummaryProgress.Phase.WRITING, 0.0).continuing(null, start)
        val early = SummaryProgress(SummaryProgress.Phase.WRITING, 0.02).continuing(first, start.plusSeconds(30))
        assertNull(early.estimatedRemaining(start.plusSeconds(30)))
        val half = SummaryProgress(SummaryProgress.Phase.WRITING, 0.5).continuing(first, start.plusSeconds(300))
        assertEquals(300.0, half.estimatedRemaining(start.plusSeconds(300))!!, 0.001)
        // Reading is followed by writing, so it never promises a time.
        val reading = SummaryProgress(SummaryProgress.Phase.READING, 0.0).continuing(null, start)
        val more = SummaryProgress(SummaryProgress.Phase.READING, 0.5).continuing(reading, start.plusSeconds(60))
        assertNull(more.estimatedRemaining(start.plusSeconds(60)))
    }
}
