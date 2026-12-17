package com.meetlaud.app.infra.engines

import com.meetlaud.domain.AudioWindow
import com.meetlaud.domain.ModelDescriptor
import com.meetlaud.domain.SpeechSegment
import com.meetlaud.domain.TranscriptionEngine
import com.meetlaud.domain.TranscriptionError
import com.meetlaud.domain.TranscriptionException
import com.meetlaud.domain.WindowResult
import com.meetlaud.engines.whisper.SegmentSink
import com.meetlaud.engines.whisper.WhisperNative
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.abs

/** Runs Whisper on the CPU with whisper.cpp, from files already on the device. As WhisperKitEngine.swift. */
class WhisperCppEngine : TranscriptionEngine {
    private val lane = engineLane()
    private var handle = 0L
    private var loadedModelID: String? = null

    override suspend fun prepare(model: ModelDescriptor, folder: File?) = withContext(lane) {
        if (loadedModelID == model.id && handle != 0L) return@withContext
        unloadInside()
        val file = modelFile(folder, ".bin") ?: throw TranscriptionException(TranscriptionError.MISSING_MODEL_FILES)
        handle = WhisperNative.load(file.path)
        if (handle == 0L) throw TranscriptionException(TranscriptionError.ENGINE_FAILED)
        loadedModelID = model.id
    }

    override suspend fun transcribe(window: AudioWindow, language: String?, hints: List<String>, progress: (Double) -> Unit): WindowResult {
        val context = currentCoroutineContext()
        return withContext(lane) {
            if (handle == 0L) throw TranscriptionException(TranscriptionError.MODEL_NOT_INSTALLED)
            // Whisper invents words for audio with nothing in it, so a window with no signal never reaches it.
            if (isSilent(window.samples)) {
                progress(1.0)
                return@withContext WindowResult(emptyList(), null)
            }
            val segments = mutableListOf<SpeechSegment>()
            // The hints are not given as a prompt, as on iOS: spellings are fixed in the text by VocabularyCorrector,
            // so both apps write the same transcript for the same audio.
            // As in WhisperKitEngine, detect the language of each piece when no language was supplied.
            // Run one at a time on the CPU, retaining only the current piece and the checkpoint window.
            val heard = mutableListOf<Pair<String, String>>()
            var start = 0
            val samples = window.samples
            for (end in pieceEnds(samples)) {
                context.ensureActive()
                val piece = if (start == 0 && end == samples.size) samples else samples.copyOfRange(start, end)
                if (!isSilent(piece)) {
                    // The coordinator adds the window offset once when it saves the transcript.
                    val offset = start / 16_000.0
                    val limit = end / 16_000.0
                    val before = segments.size
                    val detected = WhisperNative.transcribe(handle, piece, language, engineThreads, object : SegmentSink {
                        override fun onSegment(startMs: Long, endMs: Long, text: ByteArray) {
                            val from = offset + startMs / 1000.0
                            val to = minOf(limit, offset + endMs / 1000.0)
                            if (from < to) segments += SpeechSegment(from, to, String(text, Charsets.UTF_8))
                        }
                        override fun onProgress(percent: Int) = progress((start + piece.size * (percent / 100.0)) / samples.size)
                        override fun isCancelled(): Boolean = !context.isActive
                    })
                    context.ensureActive()
                    // A failed piece fails the whole checkpoint, so the retry cannot omit speech.
                    detected ?: throw TranscriptionException(TranscriptionError.ENGINE_FAILED)
                    heard += detected to segments.subList(before, segments.size).joinToString(" ") { it.text }
                }
                start = end
                progress(end.toDouble() / samples.size)
            }
            WindowResult(segments.filter { it.text.isNotBlank() }, language(heard))
        }
    }

    override suspend fun unload() = withContext(lane) { unloadInside() }

    private fun unloadInside() {
        if (handle != 0L) WhisperNative.free(handle)
        handle = 0L
        loadedModelID = null
    }

    companion object {
        /**
         * The language that most of the window's text came out in, as `WhisperKitEngine.language(of:)`. A piece with no
         * words does not count: Whisper still names a language for a quiet opening, and one heard as Russian labeled an
         * hour of English.
         */
        internal fun language(pieces: List<Pair<String, String>>): String? {
            val letters = mutableMapOf<String, Int>()
            for ((language, text) in pieces) {
                if (language.isEmpty()) continue
                val count = text.count(Char::isLetter)
                if (count > 0) letters[language] = (letters[language] ?: 0) + count
            }
            return letters.entries.maxWithOrNull(compareBy<Map.Entry<String, Int>> { it.value }.thenByDescending { it.key })?.key
        }

        /**
         * Whisper is trained on 30 s, and detects the language of each piece from its start. A piece that runs from one
         * person into the next is heard in the first one's language, and the second one's words come out translated:
         * on an 18-minute meeting in seven languages, English turned into Portuguese. A change of speaker is usually the
         * quietest moment around, so each cut is the quietest half second from 8 s to 30 s into the piece. Searching only
         * the second half, as before, left 10 of 17 changes of speaker inside a piece, and 2 now (SP-9). A mild
         * preference for later pauses keeps the encoder passes down: 15% more pieces than before. The tail keeps 5 s.
         */
        internal fun pieceEnds(samples: FloatArray): List<Int> {
            val rate = 16_000
            val maximum = 30 * rate
            if (samples.size <= maximum) return listOf(samples.size)
            val frame = rate / 50
            val energy = DoubleArray(samples.size / frame + 1)
            for (i in 1 until energy.size) {
                var sum = 0.0
                for (j in (i - 1) * frame until i * frame) sum += samples[j] * samples[j]
                energy[i] = energy[i - 1] + sum
            }
            val ends = mutableListOf<Int>()
            var start = 0
            while (samples.size - start > maximum) {
                val first = (start + SHORTEST_PIECE * rate) / frame
                val last = minOf(start + maximum, samples.size - 5 * rate) / frame
                var best = last
                var lowest = Double.POSITIVE_INFINITY
                for (i in first..last) {
                    val score = (energy[i + 13] - energy[i - 12]) * (1.0 + LATER_PREFERENCE * (last - i) / (last - first))
                    if (score <= lowest) {
                        best = i
                        lowest = score
                    }
                }
                start = best * frame
                ends += start
            }
            ends += samples.size
            return ends
        }

        /** Seconds a piece runs at least before it may be cut, unless the window ends. */
        private const val SHORTEST_PIECE = 8
        /** How much a pause at the start of the search must be quieter than one at its end to win. */
        private const val LATER_PREFERENCE = 0.25

        /** Nothing above -60 dBFS: only true silence is skipped, a quiet room still goes to the model. */
        fun isSilent(samples: FloatArray): Boolean = samples.none { abs(it) >= 0.001f }
    }
}
