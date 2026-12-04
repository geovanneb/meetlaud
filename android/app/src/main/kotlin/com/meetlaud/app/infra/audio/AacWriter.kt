package com.meetlaud.app.infra.audio

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.nio.ByteOrder

/** The encoder gave nothing back for too long. The caller keeps its source, and can try again. */
class EncoderStalledException : IOException("The AAC encoder stopped responding")

/**
 * Fails a wait on the codec that makes no progress for too long. Without it, an encoder that never returns its last
 * buffer, as some phones' encoders have been reported to do, would keep a save running forever, with no error to show
 * and nothing to try again.
 */
internal class Watchdog(private val limitNanos: Long, private val clock: () -> Long = System::nanoTime) {
    private var last = clock()

    fun progressed() {
        last = clock()
    }

    fun check() {
        if (clock() - last > limitNanos) throw EncoderStalledException()
    }
}

/**
 * Writes 16-bit mono samples to an M4A file as AAC: the format of every finished recording, the same as iOS. Feed it
 * with `write` and end with `finish`.
 *
 * It uses Google's software encoder when the phone has it, which behaves the same on every phone and is quick enough
 * for speech, rather than whichever encoder the maker lists first.
 */
class AacWriter(output: File, private val sampleRate: Int, bitRate: Int = 64000, stallLimitMillis: Long = STALL_LIMIT_MILLIS) : Closeable {
    companion object {
        /** No buffer in or out for this long means the encoder is stuck. A slow phone still moves within a second. */
        const val STALL_LIMIT_MILLIS = 30_000L
        private const val WAIT_MICROS = 10_000L
        /** Google's software encoders, newest name first. */
        private val SOFTWARE_ENCODERS = listOf("c2.android.aac.encoder", "OMX.google.aac.encoder")

        private fun encoder(): MediaCodec {
            val available = runCatching {
                MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
                    .filter { info -> info.isEncoder && info.supportedTypes.any { it.equals(MediaFormat.MIMETYPE_AUDIO_AAC, ignoreCase = true) } }
                    .map { it.name }
            }.getOrDefault(emptyList())
            val software = SOFTWARE_ENCODERS.firstOrNull { it in available }
            return software?.let { runCatching { MediaCodec.createByCodecName(it) }.getOrNull() }
                ?: MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        }
    }

    private val codec = encoder()
    private val muxer = MediaMuxer(output.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    private val info = MediaCodec.BufferInfo()
    private val watchdog = Watchdog(stallLimitMillis * 1_000_000)
    private var track = -1
    private var finished = false
    var frames = 0L
        private set

    init {
        val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, sampleRate, 1).apply {
            setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            setInteger(MediaFormat.KEY_BIT_RATE, bitRate)
            setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
        }
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        codec.start()
    }

    fun write(samples: ShortArray, count: Int = samples.size) {
        // The limit is on waiting for the codec, not on the time between calls: while recording, a minute passes
        // between segments.
        watchdog.progressed()
        var offset = 0
        while (offset < count) {
            val index = codec.dequeueInputBuffer(WAIT_MICROS)
            if (index >= 0) {
                val buffer = codec.getInputBuffer(index)!!
                buffer.clear()
                val take = minOf(count - offset, buffer.remaining() / 2)
                // Straight into the codec's buffer, with no copy per call: a 3-hour meeting is 320 million samples.
                buffer.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().put(samples, offset, take)
                codec.queueInputBuffer(index, 0, take * 2, frames * 1_000_000 / sampleRate, 0)
                frames += take
                offset += take
                watchdog.progressed()
            } else {
                watchdog.check()
            }
            drain(false)
        }
    }

    fun write(samples: FloatArray) {
        write(ShortArray(samples.size) { (samples[it].coerceIn(-1f, 1f) * 32767).toInt().toShort() })
    }

    /** Ends the stream and closes the file. Throws `EncoderStalledException` if the encoder never finishes. */
    fun finish() {
        if (finished) return
        finished = true
        watchdog.progressed()
        while (true) {
            val index = codec.dequeueInputBuffer(WAIT_MICROS)
            if (index >= 0) {
                codec.queueInputBuffer(index, 0, 0, frames * 1_000_000 / sampleRate, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                watchdog.progressed()
                break
            }
            watchdog.check()
            drain(false)
        }
        drain(true)
        close()
    }

    private fun drain(untilEnd: Boolean) {
        while (true) {
            val out = codec.dequeueOutputBuffer(info, if (untilEnd) WAIT_MICROS else 0)
            when {
                out == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    track = muxer.addTrack(codec.outputFormat)
                    muxer.start()
                    watchdog.progressed()
                }
                out >= 0 -> {
                    val data = codec.getOutputBuffer(out)!!
                    if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) info.size = 0
                    if (info.size > 0 && track >= 0) muxer.writeSampleData(track, data, info)
                    codec.releaseOutputBuffer(out, false)
                    watchdog.progressed()
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                }
                !untilEnd -> return
                else -> watchdog.check()
            }
        }
    }

    override fun close() {
        runCatching { codec.stop() }
        codec.release()
        if (track >= 0) runCatching { muxer.stop() }
        runCatching { muxer.release() }
    }
}
