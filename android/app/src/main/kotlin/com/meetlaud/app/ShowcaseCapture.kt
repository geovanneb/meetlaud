package com.meetlaud.app

import com.meetlaud.domain.AudioAssembler
import com.meetlaud.domain.AudioCaptureEngine
import com.meetlaud.domain.AudioInput
import com.meetlaud.domain.CaptureEvent
import com.meetlaud.domain.TimeInterval
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.io.File
import kotlin.math.abs
import kotlin.math.sin

/**
 * Time and a speech-like level, with no microphone: an emulator often has none that works. The counterpart of the
 * scripted engine iOS screenshots use (`--fake-capture`). Showcase only, so it never records anything.
 */
class ShowcaseCaptureEngine : AudioCaptureEngine {
    private val flow = MutableSharedFlow<CaptureEvent>(extraBufferCapacity = 64, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    override val events: Flow<CaptureEvent> = flow
    private val scope = CoroutineScope(Dispatchers.Default)
    private var clock: Job? = null
    private var recorded = 0.0

    override suspend fun start(directory: File) {
        // One second of silence where capture writes its segments, so the recording has audio to save, keep, or
        // recover, as a real one does. Without it, recovery rightly removes the recording as empty.
        directory.mkdirs()
        File(directory, com.meetlaud.app.infra.capture.PcmSegmentWriter.name(1)).writeBytes(ByteArray(24_000 * 2))
        resume()
    }

    override suspend fun pause() {
        clock?.cancel()
    }

    override suspend fun resume() {
        clock?.cancel()
        clock = scope.launch {
            while (isActive) {
                delay(100)
                recorded += 0.1
                // Syllables inside words inside phrases, so the meter looks like someone talking.
                val level = 0.15 + 0.6 * abs(sin(recorded * 9.0)) * (0.55 + 0.45 * sin(recorded * 1.7)) * (0.7 + 0.3 * sin(recorded * 0.45))
                flow.emit(CaptureEvent.Progress(recorded, level.toFloat().coerceIn(0.05f, 1f)))
            }
        }
    }

    override suspend fun stop() {
        clock?.cancel()
    }

    override suspend fun deactivate() = Unit

    override suspend fun availableInputs(): List<AudioInput> = emptyList()

    override suspend fun selectInput(input: AudioInput) = Unit
}

/**
 * Saves nothing, since the showcase records nothing, and reports progress the way a real save does. With `slow`, it
 * takes a few seconds, so the saving card can be seen and tested, as iOS does with `--slow-save`.
 */
class ShowcaseAssembler(private val slow: Boolean) : AudioAssembler {
    companion object {
        /**
         * Every save fails, as on a phone whose encoder keeps failing, so the way out (Save as WAV) can be seen and
         * tested (SP-9). As iOS's `--failing-save`. Set by the instrumented tests only.
         */
        @Volatile var fails = false
    }

    override suspend fun assemble(segments: File, into: File, progress: (Double) -> Unit): TimeInterval {
        if (fails) throw java.io.IOException("Showcase save failure")
        if (slow) {
            for (step in 1..10) {
                delay(600)
                progress(step / 10.0)
            }
        }
        return 12.0
    }

    /** One second of silence, so the share sheet has a real file to show. */
    override suspend fun writeWav(segments: File, to: File, progress: (Double) -> Unit) {
        to.parentFile?.mkdirs()
        val bytes = 24_000 * 2L
        to.writeBytes(com.meetlaud.app.infra.capture.WavWriter.header(bytes) + ByteArray(bytes.toInt()))
        progress(1.0)
    }
}
