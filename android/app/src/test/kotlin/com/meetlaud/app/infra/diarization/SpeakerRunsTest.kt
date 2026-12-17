package com.meetlaud.app.infra.diarization

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class SpeakerRunsTest {
    private val channels = WindowActivity.LOCAL_SPEAKERS
    private val frames = WindowActivity.FRAMES
    private val mask = ByteArray(frames * channels) { if (it % channels == 0) 1 else 0 }
    private val samples = FloatArray(160_000) { 0.2f }

    @Test fun aBridgedPauseProducesSeparatePrintsWithoutChangingSpeechCoverage() {
        samples.fill(0f, 72_000, 88_000)
        SpeakerClustering.separateRuns(mask, samples)
        val window = WindowActivity(0, mask)
        assertEquals(true, window.isActive(0, 0))
        assertEquals(true, window.isActive(frames - 1, 1))
        for (frame in 0 until frames) assertEquals(1, (0 until channels).count { window.isActive(frame, it) })
    }

    @Test fun breathsAndBriefSoundsDoNotSplitAPrint() {
        val original = mask.copyOf()
        samples.fill(0f, 80_000, 82_000)
        samples.fill(0f, 130_000, 145_000)
        SpeakerClustering.separateRuns(mask, samples)
        assertArrayEquals(original, mask)
    }

    @Test fun occupiedChannelsAreNeverOverwritten() {
        samples.fill(0f, 72_000, 88_000)
        mask[1] = 1
        mask[2] = 1
        val original = mask.copyOf()
        SpeakerClustering.separateRuns(mask, samples)
        assertArrayEquals(original, mask)
    }
}
