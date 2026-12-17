package com.meetlaud.app.infra.audio

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertSame
import org.junit.Test
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random

class ResamplerTest {
    private val random = Random(17)
    private val signal = FloatArray(24_013) { random.nextFloat() * 2f - 1f }

    @Test fun matchesTheOriginalSincAtEveryPhaseAcrossPacketBoundaries() {
        for (rate in listOf(8_000, 16_000, 24_000, 32_000, 48_000, 96_000)) {
            val converter = Resampler(rate, 16_000)
            val chunks = mutableListOf<FloatArray>()
            var start = 0
            for (size in listOf(1, 14, 16, 1, 1, 513, 1024, 65, 4789, 1, 2, 17, signal.size)) {
                val end = minOf(start + size, signal.size)
                chunks += converter.process(signal.copyOfRange(start, end))
                start = end
            }
            chunks += converter.process(FloatArray(0), flush = true)
            val actual = chunks.fold(FloatArray(0)) { result, next -> result + next }
            assertArrayEquals("source rate $rate", reference(rate), actual, 0f)
        }
    }

    @Test fun aFractionalImportStillUsesTheFullFilter() {
        assertArrayEquals(reference(44_100), Resampler(44_100, 16_000).process(signal, flush = true), 0f)
    }

    @Test fun sameRatePassesTheOriginalArrayThrough() {
        assertSame(signal, Resampler(16_000, 16_000).process(signal, flush = true))
    }

    private fun reference(rate: Int): FloatArray {
        if (rate == 16_000) return signal
        val cutoff = minOf(1.0, 16_000.0 / rate)
        val padded = signal + FloatArray(16)
        var at = 16.0
        val result = mutableListOf<Float>()
        while (at + 16 < padded.size) {
            var sum = 0.0
            var weight = 0.0
            for (index in at.toInt() - 15..at.toInt() + 16) {
                val x = (at - index) * cutoff
                val sinc = if (x == 0.0) 1.0 else sin(PI * x) / (PI * x)
                val w = sinc * (0.5 + 0.5 * cos(PI * (at - index) / 16))
                sum += padded[index] * w
                weight += w
            }
            result.add((sum / weight).toFloat())
            at += rate / 16_000.0
        }
        return result.toFloatArray()
    }
}
