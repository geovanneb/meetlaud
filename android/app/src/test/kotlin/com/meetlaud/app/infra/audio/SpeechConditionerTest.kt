package com.meetlaud.app.infra.audio

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertSame
import org.junit.Test
import kotlin.math.sin

class SpeechConditionerTest {
    private val conditioner = SpeechConditioner()

    @Test
    fun reusingTheWindowMatchesSeparateFilterBuffers() {
        val samples = FloatArray(48073) { i ->
            if (i < 12000) 0f else sin(i * 0.14).toFloat() * if (i < 36000) 0.02f else 1f
        }
        val original = samples.copyOf()
        val expected = conditioner.level(conditioner.highPass(samples))
        assertArrayEquals(expected, conditioner.process(samples), 0f)
        assertArrayEquals(original, samples, 0f)
        assertSame(samples, conditioner.processInPlace(samples))
        assertArrayEquals(expected, samples, 0f)
    }

    @Test
    fun shortTailIsUntouched() {
        val tail = FloatArray(1600) { 0.25f }
        val expected = tail.copyOf()
        assertSame(tail, conditioner.processInPlace(tail))
        assertArrayEquals(expected, tail, 0f)
    }
}
