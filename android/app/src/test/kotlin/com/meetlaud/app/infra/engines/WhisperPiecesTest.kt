package com.meetlaud.app.infra.engines

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class WhisperPiecesTest {
    private val rate = 16_000

    @Test fun aWindowsLanguageIsTheOneMostOfItsWordsCameOutIn() {
        assertEquals("en", WhisperCppEngine.language(listOf("ru" to "", "en" to "Good morning, everyone.", "pt" to "Oi.")))
        assertEquals(null, WhisperCppEngine.language(listOf("ru" to " ", "en" to "")))
        assertEquals("A tie goes to the first code", "es", WhisperCppEngine.language(listOf("es" to "Hola.", "pt" to "Olá.")))
    }

    @Test fun findsPausesAndIncludesTheTailExactlyOnce() {
        val samples = FloatArray(65 * rate + 1) { 0.1f }
        for (pause in listOf(21, 42)) samples.fill(0f, pause * rate, pause * rate + rate)
        val ends = WhisperCppEngine.pieceEnds(samples)
        assertEquals(3, ends.size)
        assertTrue(ends[0] in 21 * rate..22 * rate)
        assertTrue(ends[1] in 42 * rate..43 * rate)
        assertEquals(samples.size, ends.last())
    }

    @Test fun cutsAtAChangeOfSpeakerEarlyInThePiece() {
        // One person speaks for 12 s, a silent second, then another one goes on, with only a breath at 26 s. Cutting at
        // the breath left the second person's first 13 s in the first one's piece, and language.
        val samples = FloatArray(60 * rate) { 0.1f }
        samples.fill(0f, 12 * rate, 13 * rate)
        samples.fill(0.03f, 26 * rate, 26 * rate + rate / 2)
        val ends = WhisperCppEngine.pieceEnds(samples)
        assertTrue("cut at ${ends[0] / rate.toDouble()} s", ends[0] in 12 * rate..13 * rate)
    }

    @Test fun handlesExactLimitAndAvoidsTinyTrailingPieces() {
        for (size in listOf(1, 30 * rate, 30 * rate + 1, 180 * rate)) {
            val ends = WhisperCppEngine.pieceEnds(FloatArray(size))
            assertEquals(size, ends.last())
            assertTrue((listOf(0) + ends).zipWithNext().all { (a, b) -> b - a in 1..30 * rate })
            if (size <= 30 * rate) assertEquals(1, ends.size)
            else assertTrue(ends.last() - ends[ends.lastIndex - 1] >= 5 * rate)
        }
    }
}
