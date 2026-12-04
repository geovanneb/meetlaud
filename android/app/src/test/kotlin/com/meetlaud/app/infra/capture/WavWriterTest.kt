package com.meetlaud.app.infra.capture

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files

/** The WAV fallback (SP-9): every sample after a standard header, and the segments left alone. As SegmentTests.swift. */
class WavWriterTest {
    @Test
    fun theWavFallbackHoldsEverySampleAfterAStandardHeader() {
        val directory = Files.createTempDirectory("wav").toFile()
        val parts = listOf(ByteArray(48_000) { 1 }, ByteArray(48_000) { 2 }, ByteArray(24_000) { 3 })
        parts.forEachIndexed { index, bytes -> File(directory, "part-%06d.pcm".format(index + 1)).writeBytes(bytes) }
        val file = File(directory, "out/Meeting.wav")
        val steps = mutableListOf<Double>()

        WavWriter.write(directory, file) { steps += it }

        val bytes = file.readBytes()
        val header = ByteBuffer.wrap(bytes, 0, 44).order(ByteOrder.LITTLE_ENDIAN)
        assertEquals("RIFF", String(bytes, 0, 4))
        assertEquals(120_000 + 36, header.getInt(4))
        assertEquals("WAVE", String(bytes, 8, 4))
        assertEquals(1, header.getShort(22).toInt())
        assertEquals(SegmentFormat.SAMPLE_RATE, header.getInt(24))
        assertEquals(16, header.getShort(34).toInt())
        assertEquals(120_000, header.getInt(40))
        assertArrayEquals(parts.reduce { a, b -> a + b }, bytes.copyOfRange(44, bytes.size))
        assertEquals(1.0, steps.last(), 0.0)
        // The segments stay: the WAV is a copy, not a move.
        assertEquals(3, directory.listFiles { it: File -> it.extension == "pcm" }!!.size)
        assertTrue(directory.deleteRecursively())
    }
}
