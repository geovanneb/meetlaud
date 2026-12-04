package com.meetlaud.app.infra.capture

import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.sin

/**
 * Saves a long recording with the phone's real encoder, as Stop does. It checks that progress only moves forward and
 * reaches the end, and logs how long it took, so a slow phone's saving time can be measured (SP-9):
 *
 *     adb logcat -s AacAssemblerOnDevice
 *
 * Ten minutes of audio by default. For a longer run: `-e minutes 60` on `am instrument`.
 */
@RunWith(AndroidJUnit4::class)
class AacAssemblerOnDevice {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val folder = File(context.cacheDir, "assembler-test")

    @After
    fun cleanUp() {
        folder.deleteRecursively()
    }

    @Test
    fun aLongRecordingIsSavedWithProgressThatOnlyMovesForward() = runBlocking {
        val minutes = InstrumentationRegistry.getArguments().getString("minutes")?.toIntOrNull() ?: 10
        val segments = File(folder, "audio").apply { mkdirs() }
        writeSegments(segments, minutes)
        val output = File(folder, "recording.m4a")
        val fractions = mutableListOf<Double>()

        val started = System.nanoTime()
        val duration = AacAssembler().assemble(segments, output) { synchronized(fractions) { fractions += it } }
        val seconds = (System.nanoTime() - started) / 1e9

        Log.i(TAG, "Saved $minutes min of audio in %.1f s, %.0fx real time, ${output.length() / 1_000_000} MB".format(seconds, minutes * 60 / seconds))
        assertEquals(minutes * 60.0, duration, 0.5)
        assertTrue(output.length() > 0)
        assertTrue("progress reported", fractions.isNotEmpty())
        assertTrue("progress only moves forward", fractions.zipWithNext().all { (a, b) -> b >= a })
        assertEquals(1.0, fractions.last(), 0.0001)
    }

    /**
     * Encodes while recording (D-087): the closed minutes are encoded ahead, so Stop only has the last one left. Logs
     * how long Stop takes, to compare with the test above.
     */
    @Test
    fun stopIsQuickWhenClosedSegmentsWereEncodedAhead() = runBlocking {
        val minutes = InstrumentationRegistry.getArguments().getString("minutes")?.toIntOrNull() ?: 10
        val segments = File(folder, "audio").apply { mkdirs() }
        // Every minute but the last is closed, and the last one is still being written.
        writeSegments(segments, minutes - 1)
        val assembler = AacAssembler(intervalMillis = 200)
        val output = File(folder, "recording.m4a")
        assembler.encodeAhead(segments, output)
        val encoding = File(segments, SegmentEncoder.FILE_NAME)
        var stable = 0
        var size = -1L
        while (stable < 10) {
            delay(300)
            stable = if (encoding.length() == size && size > 0) stable + 1 else 0
            size = encoding.length()
        }
        writeSegments(segments, 1, first = minutes)
        val fractions = mutableListOf<Double>()

        val started = System.nanoTime()
        val duration = assembler.assemble(segments, output) { synchronized(fractions) { fractions += it } }
        val seconds = (System.nanoTime() - started) / 1e9

        Log.i(TAG, "Stop after $minutes min, encoded ahead: %.1f s".format(seconds))
        assertEquals(minutes * 60.0, duration, 0.5)
        // Everything but the newest closed minute, which capture might still be writing, so 8 of these 10.
        assertTrue("most of it was done ahead", fractions.first() >= 0.8 - 1e-9)
        assertEquals(1.0, fractions.last(), 0.0001)
        assertTrue("the work file is gone", !encoding.exists())
        assertTrue("the segments are kept", File(segments, PcmSegmentWriter.name(1)).exists())
    }

    /** One-minute segments, as capture writes them: a quiet tone with some movement, so the encoder has work to do. */
    private fun writeSegments(directory: File, minutes: Int, first: Int = 1) {
        val frames = SegmentFormat.SAMPLE_RATE * 60
        val bytes = ByteBuffer.allocate(frames * SegmentFormat.BYTES_PER_FRAME).order(ByteOrder.LITTLE_ENDIAN)
        for (minute in first until first + minutes) {
            bytes.clear()
            for (index in 0 until frames) {
                val time = index.toDouble() / SegmentFormat.SAMPLE_RATE
                val value = 0.2 * sin(2 * PI * (180 + 40 * sin(time)) * time) + 0.05 * sin(2 * PI * 1200 * time)
                bytes.putShort((value * Short.MAX_VALUE).toInt().toShort())
            }
            FileOutputStream(File(directory, PcmSegmentWriter.name(minute))).use { it.write(bytes.array()) }
        }
    }

    private companion object {
        const val TAG = "AacAssemblerOnDevice"
    }
}
