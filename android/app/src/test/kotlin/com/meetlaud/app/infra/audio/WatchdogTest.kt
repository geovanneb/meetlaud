package com.meetlaud.app.infra.audio

import org.junit.Assert.assertThrows
import org.junit.Test

/** An encoder that stops answering ends the save with an error, instead of keeping it running forever. */
class WatchdogTest {
    private var now = 0L
    private val watchdog = Watchdog(limitNanos = 30, clock = { now })

    @Test
    fun aWaitWithinTheLimitIsFine() {
        now = 30
        watchdog.check()
    }

    @Test
    fun noProgressPastTheLimitFails() {
        now = 31
        assertThrows(EncoderStalledException::class.java) { watchdog.check() }
    }

    @Test
    fun progressStartsTheLimitOver() {
        now = 25
        watchdog.progressed()
        now = 50
        watchdog.check()
        now = 56
        assertThrows(EncoderStalledException::class.java) { watchdog.check() }
    }
}
